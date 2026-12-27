import Foundation
import UIKit
import Combine
import CoreBluetooth

/// 一台被扫描到的附近房间（客机列表用）
struct DiscoveredPeer: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

/// BLE 分片重组：每条消息编码为「4 字节大端长度 + JSON」，再切成小片传输。
struct MessageFramer {
    private var buffer = Data()

    static func frame(_ payload: Data) -> Data {
        var out = Data()
        var len = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &len) { out.append(contentsOf: $0) }
        out.append(payload)
        return out
    }

    static func chunks(of framed: Data, size: Int = 160) -> [Data] {
        guard size > 0, !framed.isEmpty else { return [] }
        var result: [Data] = []
        var offset = 0
        while offset < framed.count {
            let end = min(offset + size, framed.count)
            result.append(framed.subdata(in: offset..<end))
            offset = end
        }
        return result
    }

    mutating func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var messages: [Data] = []
        while buffer.count >= 4 {
            let len = buffer.prefix(4).withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
            guard len <= 1_000_000 else { buffer.removeAll(); break }
            guard buffer.count >= 4 + Int(len) else { break }
            messages.append(buffer.subdata(in: 4..<(4 + Int(len))))
            buffer.removeSubrange(0..<(4 + Int(len)))
        }
        return messages
    }

    mutating func reset() { buffer.removeAll() }
}

/// 纯蓝牙 LE 点对点对战服务（CoreBluetooth）。
/// 主机 = Peripheral 广播房间，客机 = Central 扫描并连接。
/// 不依赖 Wi‑Fi / 同一局域网 / AWDL，关掉 Wi‑Fi 也能连。
final class BluetoothService: NSObject, ObservableObject,
                              CBCentralManagerDelegate,
                              CBPeripheralManagerDelegate,
                              CBPeripheralDelegate {

    static let shared = BluetoothService()

    private(set) var gameKind: GameKind = .gomoku

    private var serviceUUID: CBUUID {
        switch gameKind {
        case .gomoku: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000001")
        case .xiangqi: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000002")
        case .twentyFour: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000003")
        case .archery: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000004")
        case .blackjack: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000005")
        case .drawGuess: return CBUUID(string: "7A510001-1A2B-4C3D-8E4F-000000000006")
        }
    }
    private let characteristicUUID = CBUUID(string: "7A510002-1A2B-4C3D-8E4F-000000000001")
    private let localName: String

    private(set) var isHost = false
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var peerName: String?
    @Published var lastError: String?
    @Published private(set) var discoveredPeers: [DiscoveredPeer] = []

    private(set) var onMessage: ((GameMessage) -> Void)?
    private(set) var onConnected: (() -> Void)?
    private(set) var onDisconnected: (() -> Void)?
    var onAdvertisingChanged: ((Bool) -> Void)?
    var onConnectFailed: (() -> Void)?

    private weak var handlerOwner: AnyObject?

    func bind(owner: AnyObject,
              message: @escaping (GameMessage) -> Void,
              connected: (() -> Void)? = nil,
              disconnected: (() -> Void)? = nil,
              connectFailed: (() -> Void)? = nil) {
        handlerOwner = owner
        onMessage = message
        onConnected = connected
        onDisconnected = disconnected
        onConnectFailed = connectFailed
        log("界面绑定对局回调（\(type(of: owner))）")
    }

    func unbind(owner: AnyObject) {
        guard handlerOwner === owner else {
            log("忽略过期解绑（\(type(of: owner)) 已不是当前绑定者）")
            return
        }
        handlerOwner = nil
        onMessage = nil
        onConnected = nil
        onDisconnected = nil
        onConnectFailed = nil
        log("界面解绑对局回调（\(type(of: owner))）")
    }

    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var mutableCharacteristic: CBMutableCharacteristic?
    private var subscribedCentral: CBCentral?
    private var connectedPeripheral: CBPeripheral?
    private var remoteCharacteristic: CBCharacteristic?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]

    private var pendingHostStart = false
    private var pendingGuestScan = false
    private var hasOpponent = false
    private var lastPeerName: String?
    private var lastPeripheralID: UUID?
    private var restrictToLastPeer = false
    private var connectedCallbackFired = false
    private var generation = 0

    private var framer = MessageFramer()
    private var hostSendQueue: [Data] = []
    private var guestSendQueue: [Data] = []
    private var guestWriting = false

    private var connectTimeoutWorkItem: DispatchWorkItem?
    private var heartbeatTimer: Timer?
    private var lastReceivedAt = Date.distantPast

    private func reportError(_ text: String) {
        log("错误：\(text)")
        DispatchQueue.main.async { self.lastError = text }
    }

    private func log(_ text: String) {
        BluetoothLogStore.shared.record(text)
    }

    override init() {
        let base = UIDevice.current.name
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? ""
        let suffix = String(vendor.suffix(4))
        let shortBase = String(base.prefix(16))
        self.localName = suffix.isEmpty ? shortBase : "\(shortBase)#\(suffix)"
        super.init()
        log("初始化蓝牙服务（纯 BLE，本机：\(base)）")
    }

    private static func friendlyName(from raw: String) -> String {
        if let idx = raw.lastIndex(of: "#") { return String(raw[..<idx]) }
        return raw
    }

    func setGameKind(_ kind: GameKind) {
        if gameKind != kind {
            log("切换游戏类型：\(gameKind.displayName) → \(kind.displayName)")
            disconnect(source: "切换游戏")
            gameKind = kind
        }
    }

    // MARK: - 主机

    func startHosting() { startHosting(restrictToLastPeer: false) }

    private func startHosting(restrictToLastPeer: Bool) {
        generation += 1
        isHost = true
        hasOpponent = false
        isConnecting = false
        self.restrictToLastPeer = restrictToLastPeer
        if !restrictToLastPeer { lastPeerName = nil }
        cancelConnectTimeout()
        log(restrictToLastPeer ? "开始广播房间（仅等待原对手）" : "开始广播房间（纯蓝牙）")
        pendingHostStart = true
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        } else if peripheralManager?.state == .poweredOn {
            setupPeripheralService()
        }
    }

    private func setupPeripheralService() {
        guard let pm = peripheralManager, pm.state == .poweredOn else { return }
        pm.stopAdvertising()
        pm.removeAllServices()
        let characteristic = CBMutableCharacteristic(
            type: characteristicUUID,
            properties: [.write, .notify],
            value: nil,
            permissions: [.writeable])
        mutableCharacteristic = characteristic
        let service = CBMutableService(type: serviceUUID, primary: true)
        service.characteristics = [characteristic]
        pm.add(service)
    }

    func stopHosting() {
        pendingHostStart = false
        peripheralManager?.stopAdvertising()
        onAdvertisingChanged?(false)
    }

    // MARK: - 客机

    func attachAsGuest() {
        generation += 1
        isHost = false
        hasOpponent = false
        restrictToLastPeer = false
        log("作为客户端扫描附近房间（纯蓝牙）")
        startScanning()
        beginConnectTimeout()
    }

    private func startScanning() {
        pendingGuestScan = true
        discoveredPeers = []
        discoveredPeripherals = [:]
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: .main)
        } else if centralManager?.state == .poweredOn {
            beginScan()
        }
    }

    private func beginScan() {
        guard let cm = centralManager, cm.state == .poweredOn else { return }
        cm.scanForPeripherals(withServices: [serviceUUID],
                              options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        log("正在扫描附近房间…")
    }

    private func stopScanning() {
        pendingGuestScan = false
        centralManager?.stopScan()
    }

    func connect(to peerID: UUID) {
        guard let peripheral = discoveredPeripherals[peerID] else {
            reportError("这台设备已不在附近，请重新扫描")
            return
        }
        isConnecting = true
        connectedPeripheral = peripheral
        peripheral.delegate = self
        peerName = discoveredPeers.first(where: { $0.id == peerID })?.name
        log("向 \(peerName ?? "对手") 发起蓝牙连接")
        centralManager?.connect(peripheral, options: nil)
        beginConnectTimeout()
    }

    // MARK: - 重连

    func reconnectAsHost() {
        log("重连（主机）：重新广播")
        resetSession(source: "重连-主机")
        startHosting(restrictToLastPeer: true)
    }

    func reconnectAsGuest() {
        log("重连（客户端）：扫描原对手")
        resetSession(source: "重连-客户端")
        isHost = false
        hasOpponent = false
        restrictToLastPeer = true
        startScanning()
        beginConnectTimeout()
    }

    // MARK: - 超时与心跳

    private func beginConnectTimeout() {
        cancelConnectTimeout()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isConnected else { return }
            self.log("连接计时满 60 秒仍未连上（只提示，不主动断开）")
            self.reportError("还没连上：请确认主机已点「创建房间」、两台设备都开了蓝牙并允许本 App 使用蓝牙，靠近一点重试")
            self.onConnectFailed?()
        }
        connectTimeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: item)
    }

    func cancelConnectionAttempt() {
        log("关闭附近设备列表")
        cancelConnectTimeout()
        if !isConnected { stopScanning() }
    }

    private func cancelConnectTimeout() {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
    }

    private func startHeartbeat() {
        stopHeartbeat()
        lastReceivedAt = Date()
        sendRaw(.ping, logIt: false)
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isConnected else { return }
            if Date().timeIntervalSince(self.lastReceivedAt) > 10 {
                self.log("超过 10 秒没收到对方心跳，判定断线")
                self.handleDisconnected(reason: "心跳超时")
                return
            }
            self.sendRaw(.ping, logIt: false)
        }
        log("已启动连接心跳（每 2 秒）")
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    // MARK: - 发送

    func send(_ message: GameMessage) { sendRaw(message, logIt: true) }

    private func sendRaw(_ message: GameMessage, logIt: Bool) {
        guard isConnected else {
            if logIt { log("跳过发送 \(message.logName)：当前未连接") }
            return
        }
        guard let data = MessageCodec.encode(message) else {
            log("编码失败：\(message.logName)")
            return
        }
        let chunks = MessageFramer.chunks(of: MessageFramer.frame(data))
        if logIt { BluetoothLogStore.shared.recordSent(message.logName, bytes: data.count) }
        if isHost {
            hostSendQueue.append(contentsOf: chunks)
            pumpHostQueue()
        } else {
            guestSendQueue.append(contentsOf: chunks)
            pumpGuestQueue()
        }
    }

    private func pumpHostQueue() {
        guard let pm = peripheralManager, let characteristic = mutableCharacteristic,
              let central = subscribedCentral else { return }
        while let chunk = hostSendQueue.first {
            if pm.updateValue(chunk, for: characteristic, onSubscribedCentrals: [central]) {
                hostSendQueue.removeFirst()
            } else {
                break
            }
        }
    }

    private func pumpGuestQueue() {
        guard !guestWriting, let peripheral = connectedPeripheral,
              let characteristic = remoteCharacteristic,
              let chunk = guestSendQueue.first else { return }
        guestWriting = true
        peripheral.writeValue(chunk, for: characteristic, type: .withResponse)
    }

    // MARK: - 断开 / 重置

    func disconnect(source: String = "未标注") {
        let state = isConnected ? "已连接" : (isConnecting ? "连接中" : "未连接")
        log("断开连接（来自：\(source)，当时状态：\(state)）")
        if isConnected {
            sendRaw(.bye, logIt: false)
            let gen = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self = self, self.generation == gen else { return }
                self.teardown()
            }
        } else {
            teardown()
        }
    }

    func resetSession(source: String = "未标注") {
        log("重建会话（来自：\(source)，当时状态：\(isConnected ? "已连接" : (isConnecting ? "连接中" : "未连接"))）")
        generation += 1
        teardown()
    }

    private func teardown() {
        stopHosting()
        stopScanning()
        cancelConnectTimeout()
        stopHeartbeat()
        if let peripheral = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(peripheral)
        }
        peripheralManager?.removeAllServices()
        mutableCharacteristic = nil
        subscribedCentral = nil
        connectedPeripheral = nil
        remoteCharacteristic = nil
        discoveredPeers = []
        discoveredPeripherals = [:]
        hostSendQueue = []
        guestSendQueue = []
        guestWriting = false
        framer.reset()
        isConnecting = false
        isConnected = false
        hasOpponent = false
        connectedCallbackFired = false
        peerName = nil
    }

    // MARK: - 状态处理

    private func handleConnected(peerDisplayName: String?) {
        let first = !isConnected
        isConnected = true
        isConnecting = false
        hasOpponent = true
        cancelConnectTimeout()
        if let name = peerDisplayName { peerName = Self.friendlyName(from: name) }
        log("连接成功：\(peerName ?? "对手")（角色：\(isHost ? "主机" : "客户端")）")
        stopScanning()
        if isHost { peripheralManager?.stopAdvertising() }
        sendRaw(.hello(localName), logIt: false)
        startHeartbeat()
        if first && !restrictToLastPeer {
            connectedCallbackFired = true
            onConnected?()
        }
    }

    private func handleDisconnected(reason: String) {
        let was = isConnected
        let wasConnecting = isConnecting
        log("连接断开（\(reason)，之前\(was ? "已连接" : (wasConnecting ? "连接中" : "未连接"))，角色：\(isHost ? "主机" : "客户端")）")
        stopHeartbeat()
        isConnected = false
        isConnecting = false
        hasOpponent = false
        connectedCallbackFired = false
        peerName = nil
        hostSendQueue = []
        guestSendQueue = []
        guestWriting = false
        framer.reset()
        if was {
            onDisconnected?()
        } else if wasConnecting {
            reportError("连接失败：请确认双方距离较近、都开启了蓝牙并允许本 App 使用蓝牙后重试")
            onConnectFailed?()
        }
    }

    private func handleReceived(_ data: Data) {
        lastReceivedAt = Date()
        for payload in framer.append(data) {
            guard let message = MessageCodec.decode(payload) else {
                log("收到无法识别的数据（\(payload.count) 字节）")
                continue
            }
            switch message {
            case .ping:
                continue
            case .hello(let name):
                let friendly = Self.friendlyName(from: name)
                if restrictToLastPeer, let original = lastPeerName, original != name {
                    log("拒绝非原对手接入：\(friendly)")
                    sendRaw(.bye, logIt: false)
                    handleDisconnected(reason: "非原对手")
                    if !isHost, let p = connectedPeripheral {
                        centralManager?.cancelPeripheralConnection(p)
                    }
                    continue
                }
                lastPeerName = name
                peerName = friendly
                log("收到对方握手：\(friendly)")
                if isConnected && !connectedCallbackFired {
                    connectedCallbackFired = true
                    onConnected?()
                }
            case .bye:
                log("对方主动离开")
                if !isHost, let p = connectedPeripheral {
                    centralManager?.cancelPeripheralConnection(p)
                }
                handleDisconnected(reason: "对方离开")
            default:
                BluetoothLogStore.shared.recordReceived(message.logName, bytes: payload.count)
                if let handler = onMessage {
                    handler(message)
                } else {
                    log("收到 \(message.logName) 但当前没有页面处理")
                }
            }
        }
    }

    private func bluetoothStateError(_ state: CBManagerState) -> String? {
        switch state {
        case .poweredOn: return nil
        case .poweredOff: return "蓝牙没打开，请先打开蓝牙再重试"
        case .unauthorized: return "没有蓝牙权限，请在设置里允许本 App 使用蓝牙"
        case .unsupported: return "这台设备不支持蓝牙 LE"
        case .resetting: return "蓝牙正在重置，稍等几秒重试"
        default: return nil
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if let error = bluetoothStateError(central.state) {
            log("蓝牙状态：\(error)")
            if pendingGuestScan || isConnecting { reportError(error) }
            return
        }
        if pendingGuestScan { beginScan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? peripheral.name ?? "附近设备"
        discoveredPeripherals[peripheral.identifier] = peripheral
        let peer = DiscoveredPeer(id: peripheral.identifier,
                                  name: Self.friendlyName(from: advName),
                                  rssi: RSSI.intValue)
        if let idx = discoveredPeers.firstIndex(where: { $0.id == peer.id }) {
            discoveredPeers[idx] = peer
        } else {
            discoveredPeers.append(peer)
            log("发现附近房间：\(peer.name)")
        }
        if restrictToLastPeer, !isConnected, !isConnecting {
            let isOriginal = (lastPeripheralID == peripheral.identifier)
                || (lastPeerName != nil && lastPeerName == advName)
            if isOriginal {
                log("发现原对手，自动重连")
                connect(to: peripheral.identifier)
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("蓝牙链路已建立，正在发现服务…")
        lastPeripheralID = peripheral.identifier
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("连接失败：\(error?.localizedDescription ?? "未知错误")")
        handleDisconnected(reason: "连接失败")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == connectedPeripheral?.identifier else { return }
        handleDisconnected(reason: error.map { "链路断开：\($0.localizedDescription)" } ?? "链路断开")
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("发现服务失败：\(error.localizedDescription)")
            handleDisconnected(reason: "发现服务失败")
            return
        }
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            log("对方没有对战服务，可能不是同一款游戏的房间")
            handleDisconnected(reason: "服务不匹配")
            return
        }
        peripheral.discoverCharacteristics([characteristicUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("发现特征失败：\(error.localizedDescription)")
            handleDisconnected(reason: "发现特征失败")
            return
        }
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicUUID }) else {
            handleDisconnected(reason: "特征不匹配")
            return
        }
        remoteCharacteristic = characteristic
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            log("订阅通知失败：\(error.localizedDescription)")
            handleDisconnected(reason: "订阅失败")
            return
        }
        if characteristic.isNotifying {
            handleConnected(peerDisplayName: peerName)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            log("接收数据失败：\(error.localizedDescription)")
            return
        }
        if let data = characteristic.value { handleReceived(data) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guestWriting = false
        if let error = error {
            log("发送数据失败：\(error.localizedDescription)")
            guestSendQueue = []
            return
        }
        if !guestSendQueue.isEmpty { guestSendQueue.removeFirst() }
        pumpGuestQueue()
    }

    // MARK: - CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if let error = bluetoothStateError(peripheral.state) {
            log("蓝牙状态：\(error)")
            if pendingHostStart { reportError(error) }
            return
        }
        if pendingHostStart { setupPeripheralService() }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error = error {
            log("添加服务失败：\(error.localizedDescription)")
            reportError("无法开启房间广播：\(error.localizedDescription)")
            return
        }
        guard pendingHostStart else { return }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: localName
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error = error {
            log("广播启动失败：\(error.localizedDescription)")
            reportError("无法开启房间广播：\(error.localizedDescription)，请确认蓝牙已打开并允许本 App 使用蓝牙")
            return
        }
        log("房间广播已开启，等待对手加入…")
        onAdvertisingChanged?(true)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager,
                           central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        if hasOpponent {
            log("已有对手，忽略新的订阅")
            return
        }
        subscribedCentral = central
        handleConnected(peerDisplayName: nil)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager,
                           central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard central.identifier == subscribedCentral?.identifier else { return }
        subscribedCentral = nil
        handleDisconnected(reason: "对方取消订阅")
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            if let data = request.value { handleReceived(data) }
            peripheral.respond(to: request, withResult: .success)
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pumpHostQueue()
    }
}
