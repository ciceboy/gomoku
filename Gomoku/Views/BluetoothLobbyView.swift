import SwiftUI
import Combine
import MultipeerConnectivity

/// 包装系统提供的 MCBrowserViewController（附近设备发现界面）
struct PeerBrowserRepresentable: UIViewControllerRepresentable {
    let service: BluetoothService
    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> MCBrowserViewController {
        let browser = service.makeBrowser()
        let vc = MCBrowserViewController(browser: browser, session: service.session)
        vc.delegate = context.coordinator
        vc.view.tintColor = UIColor(red: 0.72, green: 0.45, blue: 0.20, alpha: 1)
        return vc
    }

    func updateUIViewController(_ uiViewController: MCBrowserViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismiss: onDismiss)
    }

    final class Coordinator: NSObject, MCBrowserViewControllerDelegate {
        let onDismiss: () -> Void
        init(onDismiss: @escaping () -> Void) { self.onDismiss = onDismiss }

        func browserViewControllerDidFinish(_ browserViewController: MCBrowserViewController) {
            onDismiss()
        }

        func browserViewControllerWasCancelled(_ browserViewController: MCBrowserViewController) {
            onDismiss()
        }
    }
}

/// 蓝牙对战房间：选择创建房间 / 加入房间
struct BluetoothLobbyView: View {
    @ObservedObject var service: BluetoothService
    @State private var showBrowser = false
    @State private var connected = false
    @State private var asHost = false
    let onConnected: () -> Void
    let onBack: () -> Void

    private var roleDescription: String {
        switch service.gameKind {
        case .gomoku: return asHost ? "你执黑棋（先手）" : "你执白棋（后手）"
        case .xiangqi: return asHost ? "你执红方（先手）" : "你执黑方（后手）"
        case .twentyFour: return asHost ? "你是主机（主持对局）" : "你是客户端（参与对局）"
        case .archery: return asHost ? "你是主机（左侧 · 首局先射）" : "你是客户端（右侧）"
        }
    }

    private var roleHint: String {
        switch service.gameKind {
        case .gomoku: return "主机执黑先手，客户端执白后手"
        case .xiangqi: return "主机执红先手，客户端执黑后手"
        case .twentyFour: return "主机生成同一组题目并主持对局"
        case .archery: return "主机在左侧、客户端在右侧，每局 3 血，10 局计分"
        }
    }

    private var createLabel: String {
        switch service.gameKind {
        case .gomoku: return "创建房间（执黑先手）"
        case .xiangqi: return "创建房间（执红先手）"
        case .twentyFour: return "创建房间（主机）"
        case .archery: return "创建房间（主机 · 左侧）"
        }
    }

    private var joinLabel: String {
        switch service.gameKind {
        case .gomoku: return "加入附近房间（执白后手）"
        case .xiangqi: return "加入附近房间（执黑后手）"
        case .twentyFour: return "加入附近房间（客户端）"
        case .archery: return "加入附近房间（客户端 · 右侧）"
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Text("蓝牙对战 · \(service.gameKind.displayName)")
                .font(.largeTitle.bold())

            Text("两台设备靠近即可直连，不需要互联网、不需要配对\n\(roleHint)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text("请两台设备都打开 Wi‑Fi 与蓝牙、允许「本地网络」权限，并关闭 VPN")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            if connected {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.green)
                    Text("已连接：\(service.peerName ?? "对手")")
                        .font(.headline)
                    Text(roleDescription)
                        .foregroundStyle(.secondary)
                    Button("开始对局") { onConnected() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .padding()
            } else {
                VStack(spacing: 16) {
                    Button {
                        asHost = true
                        service.resetSession(source: "大厅-创建房间")
                        service.startHosting()
                    } label: {
                        Label(createLabel, systemImage: "radio")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        asHost = false
                        service.resetSession(source: "大厅-加入房间")
                        service.attachAsGuest()
                        showBrowser = true
                    } label: {
                        Label(joinLabel, systemImage: "antenna.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    if asHost && service.isHost {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在广播房间，等待对手加入…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal)
            }

            Spacer()

            Button("返回") {
                service.disconnect(source: "大厅-返回")
                onBack()
            }
            .foregroundStyle(.secondary)
        }
        .padding()
        .overlay(alignment: .topTrailing) {
            BluetoothLogButton(style: .pill)
                .padding(.top, 12)
                .padding(.trailing, 16)
        }
        .sheet(isPresented: $showBrowser) {
            ZStack(alignment: .top) {
                PeerBrowserRepresentable(service: service) {
                    service.cancelConnectionAttempt()
                    showBrowser = false
                }
                if service.isConnected {
                    Text("已连接，点右上角「完成」返回大厅开始对局")
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, 56)
                } else if service.isConnecting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在连接，请稍候…")
                            .font(.footnote)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 56)
                }
            }
        }
        .onReceive(service.$isConnected.dropFirst()) { value in
            connected = value
            // 不自动收起系统设备列表：连接刚建立就销毁 MCBrowserViewController
            // 有概率把会话打断（连上几秒后断开）。让用户点右上角「完成/Done」
            // 手动返回大厅，此时数据通道已由心跳稳住。
        }
        .onAppear {
            connected = service.isConnected
            service.onConnectFailed = { showBrowser = false }
        }
        .alert("蓝牙提示", isPresented: Binding(
            get: { service.lastError != nil },
            set: { if !$0 { service.lastError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(service.lastError ?? "")
        }
    }
}
