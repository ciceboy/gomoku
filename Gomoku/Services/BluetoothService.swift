import Foundation
import UIKit
import Combine
import MultipeerConnectivity

/// 蓝牙点对点对战服务（基于 MultipeerConnectivity，底层蓝牙 LE / AWDL，无需外网、无需配对）
final class BluetoothService: NSObject, ObservableObject,
                              MCSessionDelegate,
                              MCNearbyServiceAdvertiserDelegate,
                              MCNearbyServiceBrowserDelegate {

    static let shared = BluetoothService()

    /// 当前游戏类型，进入不同游戏的蓝牙房间前由界面设置，避免两种游戏互相搜到
    private(set) var gameKind: GameKind = .gomoku
    private var serviceType: String { gameKind.serviceType }
    private let peerID: MCPeerID
    private(set) var session: MCSession!
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?

    /// 当前是否为主机（黑棋）
    private(set) var isHost = false
    /// 是否已与对手建立连接
    @Published private(set) var isConnected = false
    /// 是否正在与对手握手连接（供界面显示「正在连接…」）
    @Published private(set) var isConnecting = false
    /// 对手显示名
    @Published private(set) var peerName: String?
    /// 最近错误信息
    @Published var lastError: String?

    private(set) var onMessage: ((GameMessage) -> Void)?
    private(set) var onConnected: (() -> Void)?
    private(set) var onDisconnected: (() -> Void)?
    /// 广播状态变化（暂未使用，保留供界面将来订阅）
    var onAdvertisingChanged: ((Bool) -> Void)?
    /// 连接超时/失败时通知界面收起浏览器，允许重试
    var onConnectFailed: (() -> Void)?

    /// 当前回调的归属者（弱引用）：只有归属者本人退出时才允许清除回调，
    /// 避免 SwiftUI 重绘产生的临时 ViewModel 被销毁时把新对局页的回调清掉。
    private weak var handlerOwner: AnyObject?

    /// 由 ViewModel 绑定对局回调，并登记归属者；后绑定者自然覆盖旧绑定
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

    /// 仅当调用者仍是当前绑定者时才清除回调，避免旧页面误清新页面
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

    private var connectTimeoutWorkItem: DispatchWorkItem?
    /// 连接保活心跳：大厅等待/对局空闲时周期性发 ping，避免会话被系统回收
    private var heartbeatTimer: Timer?
    /// 是否已有对手接入（用于邀请判断，避免残留会话的 connectedPeers 误判）
    private var hasOpponent = false
    /// 上次连接成功的对手（重连时只允许原对手接入）
    private var lastPeerDisplayName: String?
    /// 仅在断线重连时限制只接受原对手；正常开房不限制，避免历史对手名残留导致拒绝一切邀请
    private var restrictToLastPeer = false

    private func reportError(_ text: String) {
        log("错误：\(text)")
        DispatchQueue.main.async { self.lastError = text }
    }

    /// 写入连接日志（任意线程可调用，内部切到主线程更新）
    private func log(_ text: String) {
        BluetoothLogStore.shared.record(text)
    }

    override init() {
        // 两台设备可能同名（都叫「iPhone」），MPC 会因此把对方当成自己导致连不上；
        // 附加设备唯一后缀以区分，界面显示时再剥离。
        let base = UIDevice.current.name
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? ""
        let suffix = String(vendor.suffix(4))
        let rawName = suffix.isEmpty ? base : "\(base)#\(suffix)"
        self.peerID = MCPeerID(displayName: rawName)
        super.init()
        self.session = makeSession()
        log("初始化蓝牙服务（本机：\(base)，标识后缀：\(suffix.isEmpty ? "无" : suffix)）")
    }

    private func makeSession() -> MCSession {
        // .optional 兼容各类设备的加密握手，避免 .required 在 AWDL/蓝牙下握手失败
        let s = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .optional)
        s.delegate = self
        return s
    }

    private static func friendlyName(from raw: String) -> String {
        if let idx = raw.lastIndex(of: "#") {
            return String(raw[..<idx])
        }
        return raw
    }

    /// 进入某个游戏的蓝牙房间前调用，切换广播/浏览的服务类型
    func setGameKind(_ kind: GameKind) {
        if gameKind != kind {
            log("切换游戏类型：\(gameKind.displayName) → \(kind.displayName)")
            disconnect(source: "切换游戏")
            gameKind = kind
        }
    }

    /// 生成本机用于浏览的 browser（供 MCBrowserViewController 首次连接使用）
    func makeBrowser() -> MCNearbyServiceBrowser {
        log("打开系统附近设备列表（服务：\(serviceType)）")
        // 强引用 browser，避免系统列表关闭后它被立即释放、连带影响刚建立的会话
        let nearbyBrowser = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
        browser = nearbyBrowser
        return nearbyBrowser
    }

    // MARK: - 主机：广播房间

    func startHosting() {
        startHosting(restrictToLastPeer: false)
    }

    private func startHosting(restrictToLastPeer: Bool) {
        isHost = true
        hasOpponent = false
        isConnecting = false
        self.restrictToLastPeer = restrictToLastPeer
        if !restrictToLastPeer {
            // 新开房允许任意设备加入，清掉上一次对战的对手记录
            lastPeerDisplayName = nil
            log("开始广播房间（服务：\(serviceType)）")
        } else {
            let original = lastPeerDisplayName.map { Self.friendlyName(from: $0) } ?? "未知"
            log("开始广播房间（仅等待原对手：\(original)）")
        }
        cancelConnectTimeout()
        advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        onAdvertisingChanged?(true)
    }

    func stopHosting() {
        let wasActive = advertiser != nil
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        if wasActive { log("停止广播") }
        onAdvertisingChanged?(false)
    }

    // MARK: - 客户端：连接成功后的会话设置

    func attachAsGuest() {
        isHost = false
        hasOpponent = false
        log("作为客户端发起连接（服务：\(serviceType)）")
        beginConnectTimeout()
    }

    // MARK: - 断线重连（保留棋局，仅允许原对手接入）

    /// 主机重连：重建干净会话并重新广播，等待原对手
    func reconnectAsHost() {
        log("重连（主机）：重建会话并广播")
        resetSession(source: "重连-主机")
        startHosting(restrictToLastPeer: true)
    }

    /// 客户端重连：重建干净会话并自动发现、自动邀请原对手
    func reconnectAsGuest() {
        log("重连（客户端）：重建会话并查找原对手")
        resetSession(source: "重连-客户端")
        isHost = false
        hasOpponent = false
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        beginConnectTimeout()
    }

    private func stopBrowsing() {
        let wasActive = browser != nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
        if wasActive { log("停止浏览附近设备") }
    }

    /// 发起连接后监控超时：只提示并不掐断正在握手的会话，避免「刚点选就被断开」
    private func beginConnectTimeout() {
        cancelConnectTimeout()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isConnected else { return }
            self.log("连接计时满 60 秒仍未连上（只提示，不主动断开）")
            self.reportError("还没连上：请确认主机已点「创建房间」、两台设备都开了 Wi‑Fi 与蓝牙、已允许「本地网络」，并关闭 VPN 后重试")
            self.onConnectFailed?()
        }
        connectTimeoutWorkItem = item
        log("开始 60 秒连接计时")
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: item)
    }

    /// 用户主动关闭浏览页时取消超时监控，避免误报
    func cancelConnectionAttempt() {
        log("关闭附近设备列表")
        cancelConnectTimeout()
    }

    private func cancelConnectTimeout() {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
    }

    /// 连接成功后启动心跳：立即发一包确认数据通道可用，之后每 2 秒一包。
    /// 心跳不写连接日志，避免刷掉真正有用的诊断记录。
    private func startHeartbeat() {
        stopHeartbeat()
        sendHeartbeat()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.sendHeartbeat()
        }
        log("已启动连接心跳（每 2 秒）")
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func sendHeartbeat() {
        guard isConnected, !session.connectedPeers.isEmpty,
              let data = MessageCodec.encode(.ping) else { return }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .unreliable)
        } catch {
            log("心跳发送失败：\(error.localizedDescription)")
        }
    }

    /// 发送消息给对手
    func send(_ message: GameMessage) {
        let name = message.logName
        guard isConnected else {
            log("跳过发送 \(name)：当前未连接")
            return
        }
        guard let data = MessageCodec.encode(message) else {
            log("编码失败：\(name)")
            return
        }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
            BluetoothLogStore.shared.recordSent(name, bytes: data.count)
        } catch {
            log("发送失败 \(name)：\(error.localizedDescription)")
            reportError("消息发送失败：\(error.localizedDescription)")
        }
    }

    /// 断开并重置会话；source 标注调用来源，便于在日志里确认是谁断开的
    func disconnect(source: String = "未标注") {
        let state = isConnected ? "已连接" : (isConnecting ? "连接中" : "未连接")
        log("断开连接（来自：\(source)，当时状态：\(state)）")
        stopHosting()
        stopBrowsing()
        cancelConnectTimeout()
        stopHeartbeat()
        isConnecting = false
        session.disconnect()
        isConnected = false
        hasOpponent = false
        peerName = nil
    }

    /// 重建一个干净会话（断线后重开对战用；保留 lastPeerDisplayName 供重连校验）
    func resetSession(source: String = "未标注") {
        log("重建会话（来自：\(source)，当时状态：\(isConnected ? "已连接" : (isConnecting ? "连接中" : "未连接"))）")
        stopHosting()
        stopBrowsing()
        cancelConnectTimeout()
        stopHeartbeat()
        isConnecting = false
        session.delegate = nil
        session.disconnect()
        session = makeSession()
        isConnected = false
        hasOpponent = false
        peerName = nil
    }

    // MARK: - MCNearbyServiceAdvertiserDelegate

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser,
                    didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?,
                    invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // 只允许一个对手加入；仅断线重连时限定原对手，正常开房一律接受
        let isAllowedPeer: Bool
        if restrictToLastPeer, let original = lastPeerDisplayName {
            isAllowedPeer = original == peerID.displayName
        } else {
            isAllowedPeer = true
        }
        let accepted = !hasOpponent && isAllowedPeer
        let peer = Self.friendlyName(from: peerID.displayName)
        log("收到邀请：\(peer)（\(accepted ? "已接受" : "已拒绝")；已有对手：\(hasOpponent ? "是" : "否")，仅限原对手：\(restrictToLastPeer ? "是" : "否")）")
        if accepted {
            invitationHandler(true, session)
        } else {
            invitationHandler(false, nil)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        log("广播启动失败：\(error.localizedDescription)")
        reportError("无法开启房间广播：\(error.localizedDescription)\n请确认已允许「本地网络」权限并打开 Wi‑Fi")
    }

    // MARK: - MCNearbyServiceBrowserDelegate（重连自动邀请）

    func browser(_ browser: MCNearbyServiceBrowser,
                 foundPeer peerID: MCPeerID,
                 withDiscoveryInfo info: [String: String]?) {
        let peer = Self.friendlyName(from: peerID.displayName)
        log("发现附近设备：\(peer)")
        // 重连时自动邀请上一次连接的对手
        guard !hasOpponent else {
            log("忽略设备 \(peer)：已有对手")
            return
        }
        if let original = lastPeerDisplayName, original != peerID.displayName {
            log("忽略设备 \(peer)：仅等待原对手 \(Self.friendlyName(from: original))")
            return
        }
        log("向 \(peer) 发出邀请")
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 20)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        log("附近设备消失：\(Self.friendlyName(from: peerID.displayName))")
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        log("搜索启动失败：\(error.localizedDescription)")
        reportError("无法搜索附近设备：\(error.localizedDescription)")
        self.onConnectFailed?()
    }

    // MARK: - MCSessionDelegate

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            let role = self.isHost ? "主机" : "客户端"
            let peer = Self.friendlyName(from: peerID.displayName)
            switch state {
            case .connected:
                self.log("连接成功：\(peer)（角色：\(role)）")
                let first = !self.isConnected
                self.isConnected = true
                self.isConnecting = false
                self.hasOpponent = true
                self.lastPeerDisplayName = peerID.displayName
                self.cancelConnectTimeout()
                self.peerName = peer
                if first { self.onConnected?() }
                // 不要在连接刚建立时停 advertiser/browser：底层蓝牙/AWDL 通道还在协商，
                // 过早停掉发现通道有概率把会话打断（表现为连上几秒后断开）。
                // 主机靠 hasOpponent 拒绝第三台设备，保留广播无副作用；
                // 断开/离开时 disconnect/resetSession 会统一停掉。
                self.startHeartbeat()
            case .notConnected:
                let was = self.isConnected
                let wasConnecting = self.isConnecting
                let previous = was ? "之前已连接" : (wasConnecting ? "之前连接中" : "之前未连接")
                self.log("连接断开：\(peer)（\(previous)，角色：\(role)）")
                self.stopHeartbeat()
                self.isConnected = false
                self.isConnecting = false
                self.hasOpponent = false
                self.peerName = nil
                if was {
                    self.onDisconnected?()
                } else if wasConnecting {
                    self.reportError("连接失败：请确认双方距离较近、都开启了 Wi‑Fi 与蓝牙，并允许「本地网络」后重试")
                }
            case .connecting:
                self.log("正在连接：\(peer)（角色：\(role)）")
                self.isConnecting = true
            @unknown default:
                break
            }
        }
    }

    func session(_ session: MCSession, didReceiveCertificate certificate: [Any]?,
                 fromPeer peerID: MCPeerID,
                 certificateHandler: @escaping (Bool) -> Void) {
        // .optional 加密下默认接受证书；显式放行，避免部分系统版本握手卡住
        log("收到证书请求：\(Self.friendlyName(from: peerID.displayName)) → 已放行")
        certificateHandler(true)
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = MessageCodec.decode(data) else {
            log("收到无法识别的数据（\(data.count) 字节，来自 \(Self.friendlyName(from: peerID.displayName))）")
            return
        }
        // 心跳只用于保活，不转发给对局页，也不写日志刷屏
        if case .ping = message { return }
        let kind = message.logName
        BluetoothLogStore.shared.recordReceived(kind, bytes: data.count)
        DispatchQueue.main.async {
            if let handler = self.onMessage {
                handler(message)
            } else {
                self.log("收到 \(kind) 但当前没有页面处理")
            }
        }
    }

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    func session(_ session: MCSession, didReceive stream: InputStream,
                 withName streamName: String, fromPeer peerID: MCPeerID) {}
}
