import SwiftUI
import Foundation

/// 木纹棋盘 + 黑白棋子（Canvas 绘制，支持点击交叉点落子）
struct BoardView: View {
    let board: Board
    let myStone: Stone
    let canPlay: Bool
    let onTap: (Int, Int) -> Void

    private let paddingFraction: CGFloat = 0.055

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let origin = CGPoint(x: (geo.size.width - side) / 2, y: (geo.size.height - side) / 2)
            let inset = side * paddingFraction
            let step = (side - 2 * inset) / CGFloat(Board.size - 1)

            ZStack {
                // 木纹底板
                woodTexture(side: side)
                    .frame(width: side, height: side)
                    .position(x: origin.x + side / 2, y: origin.y + side / 2)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)

                // 网格、星位、棋子、胜利连线
                Canvas { context, _ in
                    let gridColor = Color(red: 0.32, green: 0.20, blue: 0.10)
                    // 网格线
                    for i in 0..<Board.size {
                        let pos = inset + CGFloat(i) * step
                        context.stroke(
                            Path { p in
                                p.move(to: CGPoint(x: origin.x + inset, y: origin.y + pos))
                                p.addLine(to: CGPoint(x: origin.x + side - inset, y: origin.y + pos))
                            },
                            with: .color(gridColor.opacity(0.8)), lineWidth: max(0.6, side * 0.0018)
                        )
                        context.stroke(
                            Path { p in
                                p.move(to: CGPoint(x: origin.x + pos, y: origin.y + inset))
                                p.addLine(to: CGPoint(x: origin.x + pos, y: origin.y + side - inset))
                            },
                            with: .color(gridColor.opacity(0.8)), lineWidth: max(0.6, side * 0.0018)
                        )
                    }
                    // 星位
                    let stars = [(3, 3), (3, 11), (11, 3), (11, 11), (7, 7)]
                    for (r, c) in stars {
                        let pt = CGPoint(x: origin.x + inset + CGFloat(c) * step,
                                         y: origin.y + inset + CGFloat(r) * step)
                        let rad = max(2, step * 0.09)
                        context.fill(Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad,
                                                            width: rad * 2, height: rad * 2)),
                                     with: .color(gridColor))
                    }
                    // 胜利连线高亮
                    if case .win(_, let line) = board.result, line.count >= 2 {
                        let first = point(for: line.first!, inset: inset, step: step, origin: origin)
                        let last = point(for: line.last!, inset: inset, step: step, origin: origin)
                        context.stroke(
                            Path { p in p.move(to: first); p.addLine(to: last) },
                            with: .color(.red.opacity(0.85)), lineWidth: step * 0.14
                        )
                    }
                    // 棋子
                    let radius = step * 0.43
                    for move in board.moves {
                        let center = point(for: BoardCoord(row: move.row, col: move.col),
                                           inset: inset, step: step, origin: origin)
                        drawStone(move.stone, at: center, radius: radius, into: &context)
                    }
                    // 最后一手标记
                    if let last = board.moves.last, case .ongoing = board.result {
                        let center = point(for: BoardCoord(row: last.row, col: last.col),
                                           inset: inset, step: step, origin: origin)
                        let dotR = radius * 0.22
                        let dotColor: Color = last.stone == .black ? .white : .red
                        context.fill(Path(ellipseIn: CGRect(x: center.x - dotR, y: center.y - dotR,
                                                            width: dotR * 2, height: dotR * 2)),
                                     with: .color(dotColor))
                    }
                }

                // 整块透明手势层：按落点坐标换算交叉点，支持点击与拖动
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { value in
                                let p = value.location
                                let c = Int(round((p.x - origin.x - inset) / step))
                                let r = Int(round((p.y - origin.y - inset) / step))
                                guard r >= 0, r < Board.size, c >= 0, c < Board.size else { return }
                                // 落在交叉点附近半格内才算有效，避免棋盘外误触
                                let dx = abs(p.x - (origin.x + inset + CGFloat(c) * step))
                                let dy = abs(p.y - (origin.y + inset + CGFloat(r) * step))
                                guard dx <= step * 0.5, dy <= step * 0.5 else { return }
                                guard canPlay, board.isEmpty(r, c) else { return }
                                onTap(r, c)
                            }
                    )
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func point(for coord: BoardCoord, inset: CGFloat, step: CGFloat, origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + inset + CGFloat(coord.col) * step,
                y: origin.y + inset + CGFloat(coord.row) * step)
    }

    private func drawStone(_ stone: Stone, at center: CGPoint, radius: CGFloat, into context: inout GraphicsContext) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        // 阴影
        context.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: radius * 0.12)),
                     with: .color(.black.opacity(0.28)))
        switch stone {
        case .black:
            context.fill(Path(ellipseIn: rect), with: .color(.black))
            let hl = CGRect(x: center.x - radius * 0.55, y: center.y - radius * 0.62,
                            width: radius * 0.7, height: radius * 0.45)
            context.fill(Path(ellipseIn: hl), with: .color(.white.opacity(0.22)))
        case .white:
            context.fill(Path(ellipseIn: rect), with: .color(.white))
            context.stroke(Path(ellipseIn: rect), with: .color(.gray.opacity(0.55)), lineWidth: 1)
            let hl = CGRect(x: center.x - radius * 0.55, y: center.y - radius * 0.62,
                            width: radius * 0.7, height: radius * 0.45)
            context.fill(Path(ellipseIn: hl), with: .color(.white.opacity(0.9)))
        }
    }

    /// 程序化木纹：浅枫木底色 + 细木纹条带
    private func woodTexture(side: CGFloat) -> some View {
        Canvas { context, size in
            let base = Gradient(colors: [
                Color(red: 0.90, green: 0.73, blue: 0.48),
                Color(red: 0.82, green: 0.62, blue: 0.37)
            ])
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(base,
                                               startPoint: CGPoint(x: 0, y: 0),
                                               endPoint: CGPoint(x: size.width, y: size.height)))
            // 水平木纹细线
            var y: CGFloat = 0
            var seed = 17
            while y < size.height {
                seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
                let jitter = CGFloat(seed % 100) / 100.0
                let alpha = 0.03 + jitter * 0.06
                let lineY = y + jitter * 6
                context.stroke(
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: lineY))
                        for x in stride(from: CGFloat(0), to: size.width, by: CGFloat(24)) {
                            let wave = CGFloat(sin(Double(x * 0.02 + y * 0.05))) * 2.5
                            p.addLine(to: CGPoint(x: x, y: lineY + wave))
                        }
                    },
                    with: .color(Color(red: 0.45, green: 0.27, blue: 0.12).opacity(Double(alpha))),
                    lineWidth: 0.8 + jitter * 1.4
                )
                y += 7 + jitter * 6
            }
        }
    }
}
