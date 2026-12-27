import SwiftUI

/// 中国象棋棋盘：木纹底板 + 楚河汉界 + 九宫斜线 + 汉字棋子
struct XiangqiBoardView: View {
    let board: XiangqiBoard
    let mySide: XiangqiSide
    let selected: XiangqiCoord?
    let legalTargets: [XiangqiCoord]
    let canPlay: Bool
    let checkSide: XiangqiSide?
    let onTap: (Int, Int) -> Void

    @State private var checkPulse = false

    private let paddingFraction: CGFloat = 0.045

    /// 执黑时把棋盘旋转 180° 显示，让自己的棋子始终在下方正对自己。
    /// 只影响显示与点选映射，棋盘模型坐标和蓝牙同步坐标不变。
    private var flipped: Bool { mySide == .black }

    static func displayCoord(row: Int, col: Int, mySide: XiangqiSide) -> (row: Int, col: Int) {
        guard mySide == .black else { return (row, col) }
        return (XiangqiBoard.rows - 1 - row, XiangqiBoard.cols - 1 - col)
    }

    private func point(row: Int, col: Int, ox: CGFloat, oy: CGFloat, step: CGFloat) -> CGPoint {
        let d = Self.displayCoord(row: row, col: col, mySide: mySide)
        return CGPoint(x: ox + CGFloat(d.col) * step, y: oy + CGFloat(d.row) * step)
    }

    var body: some View {
        let pulse = checkPulse
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // 棋盘 9 列 10 行，交叉点区域按正方形格距铺满
            let insetX = w * paddingFraction
            let insetY = h * paddingFraction
            let stepX = (w - 2 * insetX) / CGFloat(XiangqiBoard.cols - 1)
            let stepY = (h - 2 * insetY) / CGFloat(XiangqiBoard.rows - 1)
            let step = min(stepX, stepY)
            let gridW = step * CGFloat(XiangqiBoard.cols - 1)
            let gridH = step * CGFloat(XiangqiBoard.rows - 1)
            let ox = (w - gridW) / 2
            let oy = (h - gridH) / 2

            ZStack {
                woodTexture(w: w, h: h)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)

                Canvas { context, _ in
                    let gridColor = Color(red: 0.30, green: 0.18, blue: 0.09)
                    let lw = max(0.6, step * 0.012)

                    // 横向 10 条线
                    for r in 0..<XiangqiBoard.rows {
                        let y = oy + CGFloat(r) * step
                        context.stroke(
                            Path { p in
                                p.move(to: CGPoint(x: ox, y: y))
                                p.addLine(to: CGPoint(x: ox + gridW, y: y))
                            }, with: .color(gridColor.opacity(0.85)), lineWidth: lw
                        )
                    }
                    // 纵向线：楚河汉界处（row 4~5 之间）断开，边线贯通
                    for c in 0..<XiangqiBoard.cols {
                        let x = ox + CGFloat(c) * step
                        if c == 0 || c == XiangqiBoard.cols - 1 {
                            context.stroke(
                                Path { p in
                                    p.move(to: CGPoint(x: x, y: oy))
                                    p.addLine(to: CGPoint(x: x, y: oy + gridH))
                                }, with: .color(gridColor.opacity(0.85)), lineWidth: lw
                            )
                        } else {
                            context.stroke(
                                Path { p in
                                    p.move(to: CGPoint(x: x, y: oy))
                                    p.addLine(to: CGPoint(x: x, y: oy + 4 * step))
                                }, with: .color(gridColor.opacity(0.85)), lineWidth: lw
                            )
                            context.stroke(
                                Path { p in
                                    p.move(to: CGPoint(x: x, y: oy + 5 * step))
                                    p.addLine(to: CGPoint(x: x, y: oy + gridH))
                                }, with: .color(gridColor.opacity(0.85)), lineWidth: lw
                            )
                        }
                    }
                    // 九宫斜线
                    let palaceTop = [
                        (CGPoint(x: ox + 3 * step, y: oy), CGPoint(x: ox + 5 * step, y: oy + 2 * step)),
                        (CGPoint(x: ox + 5 * step, y: oy), CGPoint(x: ox + 3 * step, y: oy + 2 * step))
                    ]
                    let palaceBottom = [
                        (CGPoint(x: ox + 3 * step, y: oy + 7 * step), CGPoint(x: ox + 5 * step, y: oy + 9 * step)),
                        (CGPoint(x: ox + 5 * step, y: oy + 7 * step), CGPoint(x: ox + 3 * step, y: oy + 9 * step))
                    ]
                    for (a, b) in palaceTop + palaceBottom {
                        context.stroke(Path { p in p.move(to: a); p.addLine(to: b) },
                                       with: .color(gridColor.opacity(0.85)), lineWidth: lw)
                    }
                    // 炮位 / 兵位星号标记
                    let marks = [
                        (2, 1), (2, 7), (7, 1), (7, 7),
                        (3, 0), (3, 2), (3, 4), (3, 6), (3, 8),
                        (6, 0), (6, 2), (6, 4), (6, 6), (6, 8)
                    ]
                    for (r, c) in marks {
                        let cx = ox + CGFloat(c) * step
                        let cy = oy + CGFloat(r) * step
                        let g = step * 0.07, gap = step * 0.11
                        for (sx, sy) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] {
                            if (c == 0 && sx < 0) || (c == 8 && sx > 0) { continue }
                            let x = cx + CGFloat(sx) * gap, y = cy + CGFloat(sy) * gap
                            context.stroke(
                                Path { p in
                                    p.move(to: CGPoint(x: x - g, y: y - CGFloat(sy) * g))
                                    p.addLine(to: CGPoint(x: x + g, y: y + CGFloat(sy) * g))
                                }, with: .color(gridColor.opacity(0.7)), lineWidth: lw * 0.8
                            )
                            context.stroke(
                                Path { p in
                                    p.move(to: CGPoint(x: x - CGFloat(sx) * g, y: y - g))
                                    p.addLine(to: CGPoint(x: x + CGFloat(sx) * g, y: y + g))
                                }, with: .color(gridColor.opacity(0.7)), lineWidth: lw * 0.8
                            )
                        }
                    }
                    // 楚河 / 汉界
                    let riverY = oy + 4.5 * step
                    let riverLeft = flipped ? "汉 界" : "楚 河"
                    let riverRight = flipped ? "楚 河" : "汉 界"
                    context.draw(Text(riverLeft).font(.system(size: step * 0.42, weight: .medium))
                        .foregroundColor(gridColor.opacity(0.78)),
                                 at: CGPoint(x: ox + 2 * step, y: riverY))
                    context.draw(Text(riverRight).font(.system(size: step * 0.42, weight: .medium))
                        .foregroundColor(gridColor.opacity(0.78)),
                                 at: CGPoint(x: ox + 6 * step, y: riverY))

                    // 合法落点提示
                    let dotR = step * 0.13
                    for t in legalTargets {
                        let pt = point(row: t.row, col: t.col, ox: ox, oy: oy, step: step)
                        context.fill(Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR,
                                                            width: dotR * 2, height: dotR * 2)),
                                     with: .color(Color(red: 0.1, green: 0.55, blue: 0.25).opacity(0.55)))
                    }
                    // 选中高亮
                    if let sel = selected {
                        let pt = point(row: sel.row, col: sel.col, ox: ox, oy: oy, step: step)
                        let rad = step * 0.46
                        context.stroke(Path(ellipseIn: CGRect(x: pt.x - rad, y: pt.y - rad,
                                                              width: rad * 2, height: rad * 2)),
                                       with: .color(.yellow), lineWidth: max(2, step * 0.05))
                    }
                    // 将军警示：被将军一方的将/帅外圈红色脉冲光环
                    if let check = checkSide, let general = board.generalPosition(for: check) {
                        let pt = point(row: general.row, col: general.col, ox: ox, oy: oy, step: step)
                        let ringR = step * (pulse ? 0.56 : 0.49)
                        context.fill(
                            Path(ellipseIn: CGRect(x: pt.x - ringR, y: pt.y - ringR,
                                                   width: ringR * 2, height: ringR * 2)),
                            with: .color(Color(red: 0.92, green: 0.12, blue: 0.10)
                                .opacity(pulse ? 0.22 : 0.10))
                        )
                        context.stroke(
                            Path(ellipseIn: CGRect(x: pt.x - ringR, y: pt.y - ringR,
                                                   width: ringR * 2, height: ringR * 2)),
                            with: .color(Color(red: 0.92, green: 0.10, blue: 0.08)
                                .opacity(pulse ? 0.95 : 0.65)),
                            lineWidth: max(2, step * 0.065)
                        )
                    }
                    // 棋子
                    let radius = step * 0.42
                    for r in 0..<XiangqiBoard.rows {
                        for c in 0..<XiangqiBoard.cols {
                            if let p = board.piece(at: r, col: c) {
                                let pt = point(row: r, col: c, ox: ox, oy: oy, step: step)
                                drawPiece(p, at: pt, radius: radius, into: &context)
                            }
                        }
                    }
                    // 上一手轨迹：起点虚线圈 + 连线箭头 + 终点实线圈（红/蓝区分走子方）
                    if let last = board.moves.last, case .ongoing = board.result {
                        let from = point(row: last.fromRow, col: last.fromCol, ox: ox, oy: oy, step: step)
                        let to = point(row: last.toRow, col: last.toCol, ox: ox, oy: oy, step: step)
                        let moveColor: Color = last.piece.side == .red
                            ? Color(red: 0.86, green: 0.16, blue: 0.10)
                            : Color(red: 0.10, green: 0.36, blue: 0.82)
                        let ringR = step * 0.46
                        // 起点：虚线圈
                        context.stroke(
                            Path(ellipseIn: CGRect(x: from.x - ringR, y: from.y - ringR,
                                                   width: ringR * 2, height: ringR * 2)),
                            with: .color(moveColor.opacity(0.85)),
                            style: StrokeStyle(lineWidth: max(1.5, step * 0.045),
                                               dash: [step * 0.16, step * 0.10])
                        )
                        // 终点：实线圈
                        context.stroke(
                            Path(ellipseIn: CGRect(x: to.x - ringR, y: to.y - ringR,
                                                   width: ringR * 2, height: ringR * 2)),
                            with: .color(moveColor.opacity(0.95)),
                            style: StrokeStyle(lineWidth: max(2, step * 0.055))
                        )
                        // 连线与箭头（相邻一格只画双圈，避免箭头拥挤）
                        let ddx = to.x - from.x
                        let ddy = to.y - from.y
                        let dist = CGFloat(sqrt(Double(ddx * ddx + ddy * ddy)))
                        if dist > step * 1.3 {
                            let ux = ddx / dist
                            let uy = ddy / dist
                            let trim = step * 0.46
                            let startPt = CGPoint(x: from.x + ux * trim, y: from.y + uy * trim)
                            let endPt = CGPoint(x: to.x - ux * trim, y: to.y - uy * trim)
                            context.stroke(
                                Path { p in p.move(to: startPt); p.addLine(to: endPt) },
                                with: .color(moveColor.opacity(0.62)),
                                style: StrokeStyle(lineWidth: max(2, step * 0.075), lineCap: .round)
                            )
                            let angle = atan2(Double(ddy), Double(ddx))
                            let headLen = min(step * 0.32, dist * 0.25)
                            let spread = Double.pi / 7
                            let left = CGPoint(x: Double(endPt.x) - Double(headLen) * cos(angle - spread),
                                               y: Double(endPt.y) - Double(headLen) * sin(angle - spread))
                            let right = CGPoint(x: Double(endPt.x) - Double(headLen) * cos(angle + spread),
                                                y: Double(endPt.y) - Double(headLen) * sin(angle + spread))
                            context.stroke(
                                Path { p in
                                    p.move(to: left)
                                    p.addLine(to: endPt)
                                    p.addLine(to: right)
                                },
                                with: .color(moveColor.opacity(0.85)),
                                style: StrokeStyle(lineWidth: max(2, step * 0.075),
                                                   lineCap: .round, lineJoin: .round)
                            )
                        }
                    }
                }

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onEnded { value in
                                let p = value.location
                                let c = Int(round((p.x - ox) / step))
                                let r = Int(round((p.y - oy) / step))
                                guard r >= 0, r < XiangqiBoard.rows,
                                      c >= 0, c < XiangqiBoard.cols else { return }
                                let dx = abs(p.x - (ox + CGFloat(c) * step))
                                let dy = abs(p.y - (oy + CGFloat(r) * step))
                                guard dx <= step * 0.5, dy <= step * 0.5 else { return }
                                guard canPlay else { return }
                                // 显示坐标转回棋盘模型坐标（旋转映射是自逆的）
                                let boardCoord = Self.displayCoord(row: r, col: c, mySide: mySide)
                                onTap(boardCoord.row, boardCoord.col)
                            }
                    )
            }
            .task(id: checkSide) {
                guard checkSide != nil else { checkPulse = false; return }
                while !Task.isCancelled {
                    checkPulse.toggle()
                    try? await Task.sleep(nanoseconds: 450_000_000)
                }
            }
        }
    }

    private func drawPiece(_ piece: XiangqiPiece, at center: CGPoint, radius: CGFloat,
                           into context: inout GraphicsContext) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: radius * 0.1)),
                     with: .color(.black.opacity(0.3)))
        let face = piece.side == .red
            ? Color(red: 0.98, green: 0.90, blue: 0.78)
            : Color(red: 0.96, green: 0.92, blue: 0.86)
        context.fill(Path(ellipseIn: rect), with: .color(face))
        let ring = piece.side == .red
            ? Color(red: 0.72, green: 0.16, blue: 0.12)
            : Color(red: 0.18, green: 0.16, blue: 0.15)
        context.stroke(Path(ellipseIn: rect.insetBy(dx: radius * 0.1, dy: radius * 0.1)),
                       with: .color(ring), lineWidth: max(1, radius * 0.07))
        let textColor = piece.side == .red
            ? Color(red: 0.72, green: 0.12, blue: 0.10)
            : Color(red: 0.14, green: 0.12, blue: 0.11)
        context.draw(Text(piece.name)
            .font(.system(size: radius * 1.05, weight: .bold))
            .foregroundColor(textColor), at: center)
    }

    private func woodTexture(w: CGFloat, h: CGFloat) -> some View {
        Canvas { context, size in
            let base = Gradient(colors: [
                Color(red: 0.92, green: 0.76, blue: 0.51),
                Color(red: 0.84, green: 0.64, blue: 0.39)
            ])
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(base, startPoint: .zero,
                                               endPoint: CGPoint(x: size.width, y: size.height)))
            var y: CGFloat = 0
            var seed = 29
            while y < size.height {
                seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
                let jitter = CGFloat(seed % 100) / 100.0
                context.stroke(
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: y + jitter * 5))
                        for x in stride(from: CGFloat(0), to: size.width, by: CGFloat(24)) {
                            let wave = CGFloat(sin(Double(x * 0.02 + y * 0.05))) * 2
                            p.addLine(to: CGPoint(x: x, y: y + jitter * 5 + wave))
                        }
                    },
                    with: .color(Color(red: 0.45, green: 0.27, blue: 0.12)
                        .opacity(0.03 + jitter * 0.05)),
                    lineWidth: 0.8 + jitter * 1.2
                )
                y += 8 + jitter * 5
            }
        }
    }
}
