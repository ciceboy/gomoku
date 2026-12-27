import SwiftUI

/// 21 点主菜单：单机对阵 AI / 蓝牙两人轮流坐庄对赌
struct BlackjackMenuView: View {
    private enum Stage: Identifiable {
        case lobby
        case game(BlackjackGameMode)
        var id: String {
            switch self {
            case .lobby: return "lobby"
            case .game(let mode): return "game-\(mode.id)"
            }
        }
    }
    @State private var stage: Stage?
    let onBack: () -> Void

    private let bt = BluetoothService.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.93, green: 0.96, blue: 0.93),
                                    Color(red: 0.78, green: 0.86, blue: 0.80)],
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
                        Text("21")
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(Color(red: 0.12, green: 0.42, blue: 0.32)))
                            .overlay(Circle().stroke(Color(red: 0.06, green: 0.28, blue: 0.20), lineWidth: 3))
                            .foregroundColor(.white)
                        Text("21点")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("10000 本金 · 单局 100~1000 · 轮流坐庄")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("单机对战").font(.headline)
                        Text("你执 10000 本金对阵 AI 庄家，每局下注 100~1000。\nA 算 1 或 11，J/Q/K 算 10，AI 庄家不看你点数，按软 17 建议逐张演示要牌 / 停牌，结算时一起亮牌（黑杰克 1.5 倍）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            stage = .game(.single)
                        } label: {
                            Label("开始单机对战", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(Color(red: 0.12, green: 0.42, blue: 0.32))
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("蓝牙对战").font(.headline)
                        Text("两台设备靠近直连，各持 10000 本金。\n每局轮换坐庄：闲家下注 100~1000 并先要牌 / 停牌，随后坐庄方自己一张张点要牌 / 停牌（软 17 也可继续要牌）；结算前庄家看不到闲家点数，双方停牌后一起亮牌（黑杰克 1.5 倍）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            bt.setGameKind(.blackjack)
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

                    Text("不连外网 · 无需配对 · 本金不足时可一键重置")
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
                BlackjackGameView(mode: mode, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}
