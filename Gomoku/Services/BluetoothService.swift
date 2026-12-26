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
    }

    /// 仅当调用者仍是当前绑定者时才清除回调，避免旧页面误清新页面
    func unbind(owner: AnyObject) {
        guard handlerOwner === owner else { return }
        handlerOwner = nil
        onMessage = nil
        onConnected = nil
        onDisconnected = nil
        onConnectFailed = nil
    }

    private var connectTimeoutWorkItem: DispatchWorkItem?
    /// 是否已有对手接入（用于邀请判断，避免残留会话的 connectedPeers 误判）
    private var hasOpponent = false
    /// 上次连接成功的对手（重连时只允许原对手接入）
    private var lastPeerDisplayName: String?
    /// 仅在断线重连时限制只接受原对手；正常开房不限制，避免历史对手名残留导致拒绝一切邀请
    private var restrictToLastPeer = false

    private func reportError(_ text: String) {
        DispatchQueue.main.async { self.lastError = text }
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
            disconnect()
            gameKind = kind
        }
    }

    /// 生成本机用于浏览的 browser（供 MCBrowserViewController 首次连接使用）
    func makeBrowser() -> MCNearbyServiceBrowser {
        MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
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
        }
        cancelConnectTimeout()
        advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        onAdvertisingChanged?(true)
    }

    func stopHosting() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        onAdvertisingChanged?(false)
    }

    // MARK: - 客户端：连接成功后的会话设置

    func attachAsGuest() {
        isHost = false
        hasOpponent = false
        beginConnectTimeout()
    }

    // MARK: - 断线重连（保留棋局，仅允许原对手接入）

    /// 主机重连：重建干净会话并重新广播，等待原对手
    func reconnectAsHost() {
        resetSession()
        startHosting(restrictToLastPeer: true)
    }

    /// 客户端重连：重建干净会话并自动发现、自动邀请原对手
    func reconnectAsGuest() {
        resetSession()
        isHost = false
        hasOpponent = false
        browser = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        beginConnectTimeout()
    }

    private func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
    }

    /// 发起连接后监控超时：只提示并不掐断正在握手的会话，避免「刚点选就被断开」
    private func beginConnectTimeout() {
        cancelConnectTimeout()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isConnected else { return }
            self.reportError("还没连上：请确认主机已点「创建房间」、两台设备都开了 Wi‑Fi 与蓝牙、已允许「本地网络」，并关闭 VPN 后重试")
            self.onConnectFailed?()
        }
        connectTimeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: item)
    }

    /// 用户主动关闭浏览页时取消超时监控，避免误报
    func cancelConnectionAttempt() {
        cancelConnectTimeout()
    }

    private func cancelConnectTimeout() {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
    }

    /// 发送消息给对手
    func send(_ message: GameMessage) {
        guard isConnected, let data = MessageCodec.encode(message) else { return }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
        } catch {
            reportError("消息发送失败：\(error.localizedDescription)")
        }
    }

    /// 断开并重置会话
    func disconnect() {
        stopHosting()
        stopBrowsing()
        cancelConnectTimeout()
        isConnecting = false
        session.disconnect()
        isConnected = false
        hasOpponent = false
        peerName = nil
    }

    /// 重建一个干净会话（断线后重开对战用；保留 lastPeerDisplayName 供重连校验）
    func resetSession() {
        stopHosting()
        stopBrowsing()
        cancelConnectTimeout()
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
        if !hasOpponent && isAllowedPeer {
            invitationHandler(true, session)
        } else {
            invitationHandler(false, nil)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        reportError("无法开启房间广播：\(error.localizedDescription)\n请确认已允许「本地网络」权限并打开 Wi‑Fi")
    }

    // MARK: - MCNearbyServiceBrowserDelegate（重连自动邀请）

    func browser(_ browser: MCNearbyServiceBrowser,
                 foundPeer peerID: MCPeerID,
                 withDiscoveryInfo info: [String: String]?) {
        // 重连时自动邀请上一次连接的对手
        guard !hasOpponent else { return }
        if let original = lastPeerDisplayName, original != peerID.displayName { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 20)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        reportError("无法搜索附近设备：\(error.localizedDescription)")
        self.onConnectFailed?()
    }

    // MARK: - MCSessionDelegate

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            switch state {
            case .connected:
                let first = !self.isConnected
                self.isConnected = true
                self.isConnecting = false
                self.hasOpponent = true
                self.lastPeerDisplayName = peerID.displayName
                self.cancelConnectTimeout()
                self.peerName = Self.friendlyName(from: peerID.displayName)
                if first { self.onConnected?() }
                // 延迟停止广播/浏览：连接刚建立时立刻停 advertiser/browser 有概率把会话打断
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self = self, self.isConnected else { return }
                    self.stopHosting()
                    self.stopBrowsing()
                }
            case .notConnected:
                let was = self.isConnected
                let wasConnecting = self.isConnecting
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
        certificateHandler(true)
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = MessageCodec.decode(data) else { return }
        DispatchQueue.main.async { self.onMessage?(message) }
    }

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    func session(_ session: MCSession, didReceive stream: InputStream,
                 withName streamName: String, fromPeer peerID: MCPeerID) {}
}
