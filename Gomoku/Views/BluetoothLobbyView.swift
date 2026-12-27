import SwiftUI
import Combine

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
        case .blackjack: return asHost ? "你是主机（首局坐庄）" : "你是客户端（首局闲家）"
        case .drawGuess: return asHost ? "你是主机（首轮你画）" : "你是客户端（首轮你猜）"
        }
    }

    private var roleHint: String {
        switch service.gameKind {
        case .gomoku: return "主机执黑先手，客户端执白后手"
        case .xiangqi: return "主机执红先手，客户端执黑后手"
        case .twentyFour: return "主机生成同一组题目并主持对局"
        case .archery: return "主机在左侧、客户端在右侧，每局 3 血，10 局计分"
        case .blackjack: return "各 10000 本金，每局轮换坐庄，闲家下注 100~1000"
        case .drawGuess: return "轮流画猜词，每轮 90 秒，猜对双方都得分"
        }
    }

    private var createLabel: String {
        switch service.gameKind {
        case .gomoku: return "创建房间（执黑先手）"
        case .xiangqi: return "创建房间（执红先手）"
        case .twentyFour: return "创建房间（主机）"
        case .archery: return "创建房间（主机 · 左侧）"
        case .blackjack: return "创建房间（首局坐庄）"
        case .drawGuess: return "创建房间（首轮你画）"
        }
    }

    private var joinLabel: String {
        switch service.gameKind {
        case .gomoku: return "加入附近房间（执白后手）"
        case .xiangqi: return "加入附近房间（执黑后手）"
        case .twentyFour: return "加入附近房间（客户端）"
        case .archery: return "加入附近房间（客户端 · 右侧）"
        case .blackjack: return "加入附近房间（首局闲家）"
        case .drawGuess: return "加入附近房间（首轮你猜）"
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

            Text("纯蓝牙直连：不需要连同一个 Wi‑Fi，关掉 Wi‑Fi 也能连，只需打开蓝牙")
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
        .sheet(isPresented: $showBrowser) {
            NavigationStack {
                Group {
                    if service.discoveredPeers.isEmpty {
                        VStack(spacing: 14) {
                            ProgressView()
                            Text("正在扫描附近房间…")
                                .foregroundStyle(.secondary)
                            Text("请确认对方已点「创建房间」，两台都打开蓝牙并靠近")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                    } else {
                        List(service.discoveredPeers) { peer in
                            Button {
                                service.connect(to: peer.id)
                            } label: {
                                HStack {
                                    Image(systemName: "antenna.radiowaves.left.and.right")
                                    Text(peer.name)
                                    Spacer()
                                    if service.isConnecting {
                                        ProgressView()
                                    } else {
                                        Text("\(peer.rssi) dBm")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .disabled(service.isConnecting)
                        }
                    }
                }
                .navigationTitle("附近房间")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            service.cancelConnectionAttempt()
                            showBrowser = false
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onReceive(service.$isConnected.dropFirst()) { value in
            connected = value
            if value { showBrowser = false }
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
