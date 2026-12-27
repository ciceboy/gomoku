import SwiftUI

/// 你画我猜主菜单：蓝牙双人轮流画（无单机）
struct DrawGuessMenuView: View {
    private enum Stage: Identifiable {
        case lobby
        case game
        var id: String {
            switch self {
            case .lobby: return "lobby"
            case .game: return "game"
            }
        }
    }
    @State private var stage: Stage?
    @State private var totalRounds = 6
    let onBack: () -> Void

    private let bt = BluetoothService.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.96, green: 0.94, blue: 0.98),
                                    Color(red: 0.84, green: 0.80, blue: 0.92)],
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
                        Text("画")
                            .font(.system(size: 36, weight: .heavy))
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(Color(red: 0.48, green: 0.36, blue: 0.78)))
                            .overlay(Circle().stroke(Color(red: 0.34, green: 0.24, blue: 0.60), lineWidth: 3))
                            .foregroundColor(.white)
                        Text("你画我猜")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("蓝牙双人 · 轮流画 · 每轮 90 秒")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("蓝牙对战").font(.headline)
                        Text("两台设备靠近直连，轮流当画的人：画的人看题目作画，对方在输入框里猜词。猜对后猜的人得基础分加剩余时间奖励，画的人也得分；超时或放弃不得分。总轮数由创建房间的主机决定。")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text("总轮数（主机决定）").font(.caption).foregroundStyle(.secondary)
                        Picker("总轮数", selection: $totalRounds) {
                            Text("4 轮").tag(4)
                            Text("6 轮").tag(6)
                            Text("10 轮").tag(10)
                        }
                        .pickerStyle(.segmented)

                        Button {
                            bt.setGameKind(.drawGuess)
                            stage = .lobby
                        } label: {
                            Label("创建 / 加入房间", systemImage: "antenna.radiowaves.left.and.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(Color(red: 0.48, green: 0.36, blue: 0.78))
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    Text("不连外网 · 无需配对 · 只能双人玩")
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
                    stage = .game
                }, onBack: {
                    stage = nil
                })
            case .game:
                DrawGuessGameView(totalRounds: totalRounds, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}
