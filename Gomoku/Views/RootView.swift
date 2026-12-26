import SwiftUI

/// 启动入口：选择游戏（五子棋 / 中国象棋）
struct RootView: View {
    @State private var selectedGame: GameKind?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.97, green: 0.95, blue: 0.90),
                                    Color(red: 0.89, green: 0.83, blue: 0.72)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                VStack(spacing: 8) {
                    Text("七卡小游戏")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                    Text("选择一款游戏 · 支持单机 AI 与蓝牙直连")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 24)

                VStack(spacing: 16) {
                    gameCard(for: .gomoku)
                    gameCard(for: .xiangqi)
                }
                .padding(.horizontal, 24)

                Spacer()
                Text("不连外网 · 无需配对")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 20)
            }
        }
        .fullScreenCover(item: $selectedGame) { kind in
            switch kind {
            case .gomoku:
                GomokuMenuView { selectedGame = nil }
            case .xiangqi:
                XiangqiMenuView { selectedGame = nil }
            }
        }
    }

    private func gameCard(for kind: GameKind) -> some View {
        Button { selectedGame = kind } label: {
            HStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(kind == .gomoku ? Color.black.opacity(0.08) : Color(red: 0.78, green: 0.16, blue: 0.12).opacity(0.12))
                        .frame(width: 68, height: 68)
                    if kind == .gomoku {
                        HStack(spacing: -6) {
                            Circle().fill(.black).frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                            Circle().fill(.white).frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.gray, lineWidth: 1))
                        }
                    } else {
                        Text("将")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(Color(red: 0.72, green: 0.12, blue: 0.10))
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(Color(red: 0.98, green: 0.90, blue: 0.78)))
                            .overlay(Circle().stroke(Color(red: 0.72, green: 0.16, blue: 0.12), lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.displayName)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.primary)
                    Text(kind.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
