import Foundation
import UIKit
import Combine
import MultipeerConnectivity

/// 蓝牙点对点对战服务（基于 MultipeerConnectivity，底层蓝牙 LE / AWDL，无需外网、无需配对）
final class BluetoothService: NSObject, ObservableObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {

    static let shared = BluetoothService()

    private let serviceType = "gomoku-bt"
    private let peerID: MCPeerID
    private(set) var session: MCSession!
    private var advertiser: MCNearbyServiceAdvertiser?

    /// 当前是否为主机（黑棋）
    private(set) var isHost = false
    /// 是否已与对手建立连接
    @Published private(set) var isConnected = false
    /// 对手显示名
    @Published private(set) var peerName: String?
    /// 最近错误信息
    @Published var lastError: String?

    var onMessage: ((GameMessage) -> Void)?
    var onConnected: (() -> Void)?
    var onDisconnected: (() -> Void)?
    var onAdvertisingChanged: ((Bool) -> Void)?

    private func reportError(_ text: String) {
        lastError = text
    }

    override init() {
        let name = UIDevice.current.name
        self.peerID = MCPeerID(displayName: name)
        super.init()
        self.session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        self.session.delegate = self
    }

    /// 生成本机用于浏览的 browser（供 MCBrowserViewController 使用）
    func makeBrowser() -> MCNearbyServiceBrowser {
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
        browser.delegate = self
        return browser
    }

    // MARK: - 主机：广播房间

    func startHosting() {
        isHost = true
        stopBrowsingOnly()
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

    private func stopBrowsingOnly() {
        // MCBrowserViewController 自己持有 browser，这里无需操作
    }

    // MARK: - 客户端：连接成功后的会话设置

    func attachAsGuest() {
        isHost = false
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
        session.disconnect()
        isConnected = false
        peerName = nil
    }

    /// 重建一个干净会话（断线后重开对战用）
    func resetSession() {
        stopHosting()
        session.delegate = nil
        session.disconnect()
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        isConnected = false
        peerName = nil
    }

    // MARK: - MCNearbyServiceAdvertiserDelegate

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser,
                    didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?,
                    invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // 只允许一个对手加入
        if session.connectedPeers.isEmpty {
            invitationHandler(true, session)
        } else {
            invitationHandler(false, nil)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        reportError("无法开启房间广播：\(error.localizedDescription)")
    }

    // MARK: - MCNearbyServiceBrowserDelegate

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        reportError("无法搜索附近房间：\(error.localizedDescription)")
    }

    // MARK: - MCSessionDelegate

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            switch state {
            case .connected:
                let first = !self.isConnected
                self.isConnected = true
                self.peerName = peerID.displayName
                self.stopHosting()
                if first { self.onConnected?() }
            case .notConnected:
                let was = self.isConnected
                self.isConnected = false
                self.peerName = nil
                if was { self.onDisconnected?() }
            case .connecting:
                break
            @unknown default:
                break
            }
        }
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
