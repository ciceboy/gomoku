import SwiftUI

/// 五子棋主菜单：单机对战 / 蓝牙对战
struct GomokuMenuView: View {
    @State private var difficulty: AIDifficulty = .medium
    @State private var humanStone: Stone = .black
    /// 大厅与对局共用一个 fullScreenCover 内的 stage，避免「关大厅」和「开对局」同帧竞争
    private enum Stage: Identifiable {
        case lobby
        case game(GameMode)
        var id: String {
            switch self {
            case .lobby: return "lobby"
            case .game(let mode): return "game-\(String(describing: mode))"
            }
        }
    }
    @State private var stage: Stage?
    let onBack: () -> Void

    private let bt = BluetoothService.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.97, green: 0.94, blue: 0.88),
                                    Color(red: 0.90, green: 0.82, blue: 0.68)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        Button { onBack() } label: {
                            Label("选择游戏", systemImage: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(.ultraThinMaterial, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.top, 14)

                    VStack(spacing: 8) {
                        HStack(spacing: 12) {
                            Circle().fill(.black).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 1))
                            Circle().fill(.white).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color.gray, lineWidth: 1))
                        }
                        Text("五子棋")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("蓝牙直连对战 · 单机五档 AI")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("单机对战").font(.headline)

                        Text("AI 难度").font(.caption).foregroundStyle(.secondary)
                        Picker("AI 难度", selection: $difficulty) {
                            ForEach(AIDifficulty.allCases) { d in
                                Text(d.rawValue).tag(d)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(difficulty.description)
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        Text("我方执子").font(.caption).foregroundStyle(.secondary)
                        Picker("我方执子", selection: $humanStone) {
                            Text("黑棋（先手）").tag(Stone.black)
                            Text("白棋（后手）").tag(Stone.white)
                        }
                        .pickerStyle(.segmented)

                        Button {
                            stage = .game(.singlePlayer(difficulty: difficulty, humanStone: humanStone))
                        } label: {
                            Label("开始单机对战", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.top, 4)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("蓝牙对战").font(.headline)
                        Text("两台设备靠近直连，不连外网、无需配对")
                            .font(.caption).foregroundStyle(.secondary)
                        Button {
                            bt.setGameKind(.gomoku)
                            stage = .lobby
                        } label: {
                            Label("创建 / 加入房间", systemImage: "antenna.radiowaves.left.and.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    Text("15×15 休闲规则 · 连五即胜")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 12)
                }
            }
        }
        .fullScreenCover(item: $stage) { presentedStage in
            switch presentedStage {
            case .lobby:
                BluetoothLobbyView(service: bt, onConnected: {
                    // 同一个 cover 内切到对局页，不再同时关闭大厅 + 打开对局
                    stage = .game(.bluetooth)
                }, onBack: {
                    stage = nil
                })
            case .game(let mode):
                GameView(mode: mode, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}

extension GameMode: Identifiable {
    var id: String {
        switch self {
        case .singlePlayer(let d, let s): return "single-\(d.rawValue)-\(s.rawValue)"
        case .bluetooth: return "bluetooth"
        }
    }
}

extension XiangqiGameMode: Identifiable {
    var id: String {
        switch self {
        case .singlePlayer(let d, let s): return "single-\(d.rawValue)-\(s.rawValue)"
        case .bluetooth: return "bluetooth"
        }
    }
}
