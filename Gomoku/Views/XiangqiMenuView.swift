import SwiftUI

/// 中国象棋主菜单：单机对战 / 蓝牙对战
struct XiangqiMenuView: View {
    @State private var difficulty: AIDifficulty = .medium
    @State private var humanSide: XiangqiSide = .red
    private enum Stage: Identifiable {
        case lobby
        case game(XiangqiGameMode)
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
            LinearGradient(colors: [Color(red: 0.96, green: 0.92, blue: 0.86),
                                    Color(red: 0.87, green: 0.79, blue: 0.66)],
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
                        Text("将")
                            .font(.system(size: 40, weight: .bold))
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(Color(red: 0.98, green: 0.90, blue: 0.78)))
                            .overlay(Circle().stroke(Color(red: 0.72, green: 0.16, blue: 0.12), lineWidth: 3))
                            .foregroundColor(Color(red: 0.72, green: 0.12, blue: 0.10))
                        Text("中国象棋")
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
                        Picker("我方执子", selection: $humanSide) {
                            Text("红方（先手）").tag(XiangqiSide.red)
                            Text("黑方（后手）").tag(XiangqiSide.black)
                        }
                        .pickerStyle(.segmented)

                        Button {
                            stage = .game(.singlePlayer(difficulty: difficulty, humanSide: humanSide))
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
                        Text("两台设备靠近直连，不连外网、无需配对\n主机执红先手，客户端执黑后手")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            bt.setGameKind(.xiangqi)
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

                    Text("楚河汉界 · 将死为胜")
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
                    stage = .game(.bluetooth)
                }, onBack: {
                    stage = nil
                })
            case .game(let mode):
                XiangqiGameView(mode: mode, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}
