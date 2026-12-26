import SwiftUI

/// 24 点主菜单：单人挑战 / 蓝牙竞速 / 蓝牙抢答
struct TwentyFourMenuView: View {
    @State private var btMode: TwentyFourNetMode = .race
    @State private var calcMode: TwentyFourCalcMode = .integer
    private enum Stage: Identifiable {
        case lobby
        case game(TwentyFourGameMode)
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
            LinearGradient(colors: [Color(red: 0.97, green: 0.95, blue: 0.90),
                                    Color(red: 0.89, green: 0.83, blue: 0.72)],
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
                        Text("24")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(Color(red: 0.80, green: 0.36, blue: 0.16)))
                            .overlay(Circle().stroke(Color(red: 0.62, green: 0.24, blue: 0.08), lineWidth: 3))
                        Text("算 24 点")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                        Text("四个数字各用一次 · 用 + − × ÷ 凑出 24")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    // 计算规则（整数 / 分数）
                    VStack(alignment: .leading, spacing: 10) {
                        Text("计算规则").font(.headline)
                        Picker("计算规则", selection: $calcMode) {
                            Text("整数模式").tag(TwentyFourCalcMode.integer)
                            Text("分数模式").tag(TwentyFourCalcMode.fraction)
                        }
                        .pickerStyle(.segmented)
                        Text(calcMode == .integer
                             ? "只用整数计算，÷ 必须整除；出题保证有整数解"
                             : "允许分数中间结果，如 8 ÷ (3 − 8 ÷ 3) = 24")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    // 单人挑战
                    VStack(alignment: .leading, spacing: 10) {
                        Text("单人挑战").font(.headline)
                        Text("10 道题计时挑战，答对自动进入下一题，可跳过；结束后统计答对题数与用时")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            stage = .game(.single(calcMode))
                        } label: {
                            Label("开始单人挑战", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    // 蓝牙对战
                    VStack(alignment: .leading, spacing: 12) {
                        Text("蓝牙对战").font(.headline)
                        Text("两台设备靠近直连，不连外网、无需配对。双方做同一组 10 道题。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("对战模式", selection: $btMode) {
                            Text("竞速模式").tag(TwentyFourNetMode.race)
                            Text("抢答模式").tag(TwentyFourNetMode.buzz)
                        }
                        .pickerStyle(.segmented)
                        Text(btMode == .race
                             ? "竞速模式：同时开赛，各自答题，谁先完成 10 道题谁获胜"
                             : "抢答模式：逐题抢答，抢到者 15 秒内作答；答对得 1 分，答错或超时对方补答，10 题后分高者胜")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("对战的整数 / 分数规则由主机创建房间时的选择决定，客机会自动同步")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            bt.setGameKind(.twentyFour)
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

                    Text(calcMode == .integer
                         ? "点数字卡与运算符合并计算 · 当前：整数模式"
                         : "点数字卡与运算符合并计算 · 当前：分数模式")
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
                    stage = .game(.bluetooth(btMode, calcMode))
                }, onBack: {
                    stage = nil
                })
            case .game(let mode):
                TwentyFourGameView(mode: mode, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}
