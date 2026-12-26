import SwiftUI

/// 弓箭对决主菜单：单机五档 / 蓝牙 10 局对战
struct ArcheryMenuView: View {
    @State private var difficulty: ArcheryDifficulty = .easy
    private enum Stage: Identifiable {
        case lobby
        case game(ArcheryGameMode)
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
            LinearGradient(colors: [Color(red: 0.97, green: 0.94, blue: 0.86),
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
                        Text("弓")
                            .font(.system(size: 34, weight: .heavy))
                            .foregroundColor(.white)
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(LinearGradient(colors: [Color(red: 0.78, green: 0.48, blue: 0.20),
                                                                            Color(red: 0.56, green: 0.30, blue: 0.10)],
                                                                     startPoint: .top, endPoint: .bottom)))
                            .overlay(Circle().stroke(Color(red: 0.42, green: 0.23, blue: 0.08), lineWidth: 3))
                        Text("弓箭对决")
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                        Text("拖动拉弓 · 3 血对决 · 蓝牙 10 局")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    // 单机
                    VStack(alignment: .leading, spacing: 12) {
                        Text("单机对战").font(.headline)
                        Text("双方各 3 点血，命中一箭扣 1 点血，先打空对手获胜；难度由简单到无敌依次增强")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Picker("难度", selection: $difficulty) {
                            ForEach(ArcheryDifficulty.allCases) { d in
                                Text(d.displayName).tag(d)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(difficulty.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        Button {
                            stage = .game(.single(difficulty))
                        } label: {
                            Label("开始单机对战", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.top, 2)
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                    // 蓝牙
                    VStack(alignment: .leading, spacing: 12) {
                        Text("蓝牙对战").font(.headline)
                        Text("每局双方 3 点血，随机生成障碍；共 10 局按获胜局数计分，若 5:5 则加赛第 11 局，胜者以 6:5 拿下整场。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            bt.setGameKind(.archery)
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

                    Text("按住并向反方向拖动拉弓，松手发射 · 障碍每局刷新")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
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
                ArcheryGameView(mode: mode, onBackToMenu: {
                    stage = nil
                })
            }
        }
    }
}
