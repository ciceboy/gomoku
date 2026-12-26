import SwiftUI

/// 弓箭战场画布：双方角色、障碍、预瞄轨迹、飞行箭与命中效果
struct ArcheryBoardView: View {
    let state: ArcheryMatchState
    let mySide: ArcherySide
    let arrowPosition: ArcheryPoint?
    let arrowAngle: Double
    let hitMarker: ArcheryPoint?
    let hitSide: ArcherySide?
    /// 拉弓瞄准角度（弧度）与力度（0~1）；nil 表示当前没有在拉弓
    let aimAngle: Double?
    let aimPower: Double
    let canShoot: Bool
    let onAim: (Double, Double) -> Void
    let onFire: (Double, Double) -> Void
    let onCancelAim: () -> Void

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                LinearGradient(colors: [Color(red: 0.99, green: 0.94, blue: 0.82),
                                        Color(red: 0.95, green: 0.83, blue: 0.62),
                                        Color(red: 0.89, green: 0.73, blue: 0.49)],
                               startPoint: .top, endPoint: .bottom)
                Canvas { context, canvasSize in
                    draw(context: &context, size: canvasSize)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(red: 0.55, green: 0.35, blue: 0.18).opacity(0.35), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .gesture(dragGesture(size: size), including: canShoot ? .all : .none)
        }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { value in
                guard size.width > 0, size.height > 0 else { return }
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height) * ArcheryArena.height
                onAim(dx, dy)
            }
            .onEnded { value in
                guard size.width > 0, size.height > 0 else {
                    onCancelAim()
                    return
                }
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height) * ArcheryArena.height
                if hypot(dx, dy) > 0.04 {
                    onFire(dx, dy)
                } else {
                    onCancelAim()
                }
            }
    }

    // MARK: - 坐标转换

    private func convert(_ p: ArcheryPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(p.x) * size.width,
                y: CGFloat(p.y / ArcheryArena.height) * size.height)
    }

    private func rect(_ r: ArcheryRect, _ size: CGSize) -> CGRect {
        let a = convert(ArcheryPoint(x: r.x, y: r.y), size)
        let b = convert(ArcheryPoint(x: r.maxX, y: r.maxY), size)
        return CGRect(x: a.x, y: a.y, width: max(0, b.x - a.x), height: max(0, b.y - a.y))
    }

    // MARK: - 绘制

    private func draw(context: inout GraphicsContext, size: CGSize) {
        drawSun(context: &context, size: size)
        drawGround(context: &context, size: size)
        drawObstacles(context: &context, size: size)
        drawArcher(context: &context, size: size, side: .host)
        drawArcher(context: &context, size: size, side: .guest)
        drawArrow(context: &context, size: size)
        drawHitMarker(context: &context, size: size)
    }

    private func drawSun(context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.78, y: size.height * 0.16)
        let radius = size.width * 0.075
        let sunRect = CGRect(x: center.x - radius, y: center.y - radius,
                             width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: sunRect),
                     with: .color(Color(red: 1.0, green: 0.88, blue: 0.55).opacity(0.85)))
    }

    private func drawGround(context: inout GraphicsContext, size: CGSize) {
        let groundTop = convert(ArcheryPoint(x: 0, y: ArcheryArena.groundY), size).y
        let groundRect = CGRect(x: 0, y: groundTop, width: size.width, height: size.height - groundTop)
        context.fill(Path(groundRect), with: .color(Color(red: 0.63, green: 0.43, blue: 0.24)))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: groundTop))
        line.addLine(to: CGPoint(x: size.width, y: groundTop))
        context.stroke(line, with: .color(Color(red: 0.42, green: 0.27, blue: 0.13)), lineWidth: 2.5)

        // 木板纹理
        let plankGap = max(18, size.height * 0.055)
        var y = groundTop + plankGap
        while y < size.height {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(p, with: .color(Color.black.opacity(0.08)), lineWidth: 1)
            y += plankGap
        }
    }

    private func drawObstacles(context: inout GraphicsContext, size: CGSize) {
        for obstacle in state.obstacles {
            let r = rect(obstacle.rect, size)
            let path = Path(roundedRect: r, cornerRadius: min(6, r.width * 0.25))
            let fillColor: Color = obstacle.isHanging
                ? Color(red: 0.58, green: 0.59, blue: 0.61)
                : Color(red: 0.66, green: 0.46, blue: 0.27)
            context.fill(path, with: .color(fillColor))
            context.stroke(path, with: .color(Color(red: 0.28, green: 0.18, blue: 0.09).opacity(0.7)),
                           lineWidth: 1.5)
            // 顶部高光
            var highlight = Path()
            highlight.move(to: CGPoint(x: r.minX + 3, y: r.minY + 3))
            highlight.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY + 3))
            context.stroke(highlight, with: .color(Color.white.opacity(0.28)), lineWidth: 1.5)

            if obstacle.isHanging {
                // 悬空障碍画两条吊绳
                var rope = Path()
                rope.move(to: CGPoint(x: r.midX - r.width * 0.25, y: 0))
                rope.addLine(to: CGPoint(x: r.midX - r.width * 0.25, y: r.minY))
                rope.move(to: CGPoint(x: r.midX + r.width * 0.25, y: 0))
                rope.addLine(to: CGPoint(x: r.midX + r.width * 0.25, y: r.minY))
                context.stroke(rope, with: .color(Color(red: 0.36, green: 0.25, blue: 0.15).opacity(0.7)),
                               lineWidth: 1.2)
            }
        }
    }

    private func drawArcher(context: inout GraphicsContext, size: CGSize, side: ArcherySide) {
        let body = rect(ArcheryArena.bodyRect(of: side), size)
        let cx = body.midX
        let w = body.width
        let h = body.height
        let top = body.minY
        let bottom = body.maxY

        let coat = side == .host
            ? Color(red: 0.76, green: 0.23, blue: 0.16)
            : Color(red: 0.18, green: 0.34, blue: 0.60)
        let coatDark = side == .host
            ? Color(red: 0.52, green: 0.13, blue: 0.09)
            : Color(red: 0.10, green: 0.21, blue: 0.40)
        let skin = Color(red: 0.96, green: 0.80, blue: 0.62)

        // 地面阴影
        let shadowRect = CGRect(x: cx - w * 0.55, y: bottom - h * 0.05,
                                width: w * 1.1, height: h * 0.10)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.18)))

        // 腿
        var legs = Path()
        legs.move(to: CGPoint(x: cx - w * 0.14, y: bottom - h * 0.38))
        legs.addLine(to: CGPoint(x: cx - w * 0.20, y: bottom))
        legs.move(to: CGPoint(x: cx + w * 0.14, y: bottom - h * 0.38))
        legs.addLine(to: CGPoint(x: cx + w * 0.20, y: bottom))
        context.stroke(legs, with: .color(coatDark),
                       style: StrokeStyle(lineWidth: max(3, w * 0.10), lineCap: .round))

        // 身体
        let torsoRect = CGRect(x: cx - w * 0.22, y: top + h * 0.27,
                               width: w * 0.44, height: h * 0.40)
        context.fill(Path(roundedRect: torsoRect, cornerRadius: w * 0.12), with: .color(coat))
        context.stroke(Path(roundedRect: torsoRect, cornerRadius: w * 0.12),
                       with: .color(coatDark), lineWidth: 1.5)

        // 头
        let headRadius = w * 0.23
        let headCenter = CGPoint(x: cx, y: top + h * 0.15)
        let headRect = CGRect(x: headCenter.x - headRadius, y: headCenter.y - headRadius,
                              width: headRadius * 2, height: headRadius * 2)
        context.fill(Path(ellipseIn: headRect), with: .color(skin))
        context.stroke(Path(ellipseIn: headRect), with: .color(coatDark.opacity(0.7)), lineWidth: 1.2)

        // 头发/头盔
        var helmet = Path()
        helmet.addArc(center: headCenter, radius: headRadius,
                      startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
        context.stroke(helmet, with: .color(coatDark),
                       style: StrokeStyle(lineWidth: max(2, w * 0.07), lineCap: .round))

        // 弓与搭在弦上的箭（拉弓时随方向、力度变化）
        drawBowAndArrow(context: &context, side: side, body: body)

        // 命中闪烁
        if hitSide == side {
            let flashRect = body.insetBy(dx: -w * 0.15, dy: -h * 0.04)
            context.fill(Path(roundedRect: flashRect, cornerRadius: w * 0.2),
                         with: .color(Color.white.opacity(0.35)))
            context.stroke(Path(ellipseIn: flashRect), with: .color(Color.red.opacity(0.75)), lineWidth: 2.5)
        }
    }

    /// 绘制射手手中的弓、弓弦与（拉弓时）搭在弦上的箭
    private func drawBowAndArrow(context: inout GraphicsContext, side: ArcherySide, body: CGRect) {
        let w = body.width
        let h = body.height
        let facing: CGFloat = side == .host ? 1 : -1
        let grip = CGPoint(x: body.midX + facing * w * 0.85, y: body.minY + h * 0.42)

        let aiming = side == mySide && aimAngle != nil
        let angle: Double = aiming ? (aimAngle ?? 0.0) : (side == .host ? 0.0 : Double.pi)
        let power: CGFloat = aiming ? CGFloat(min(max(aimPower, 0), 1)) : 0
        let radius = h * 0.28
        let halfSpan = 62.0 * Double.pi / 180.0
        let ux = CGFloat(cos(angle))
        let uy = CGFloat(sin(angle))

        // 弓身弧线：朝射击方向鼓起
        let segments = 18
        var bow = Path()
        for i in 0...segments {
            let a = angle - halfSpan + (2 * halfSpan) * Double(i) / Double(segments)
            let pt = CGPoint(x: grip.x + radius * CGFloat(cos(a)),
                             y: grip.y + radius * CGFloat(sin(a)))
            if i == 0 { bow.move(to: pt) } else { bow.addLine(to: pt) }
        }
        context.stroke(bow, with: .color(Color(red: 0.34, green: 0.20, blue: 0.10)),
                       style: StrokeStyle(lineWidth: max(2.2, w * 0.16), lineCap: .round, lineJoin: .round))

        // 弓梢
        let endA = angle - halfSpan
        let endB = angle + halfSpan
        let tipA = CGPoint(x: grip.x + radius * CGFloat(cos(endA)), y: grip.y + radius * CGFloat(sin(endA)))
        let tipB = CGPoint(x: grip.x + radius * CGFloat(cos(endB)), y: grip.y + radius * CGFloat(sin(endB)))

        // 弓弦：弦中点随力度向反方向拉回
        let restDist = radius * CGFloat(cos(halfSpan))
        let nockDist = restDist - power * radius * 0.62
        let nock = CGPoint(x: grip.x + nockDist * ux, y: grip.y + nockDist * uy)
        var string = Path()
        string.move(to: tipA)
        string.addLine(to: nock)
        string.addLine(to: tipB)
        context.stroke(string, with: .color(Color.black.opacity(aiming ? 0.55 : 0.40)),
                       style: StrokeStyle(lineWidth: max(1.2, w * 0.06), lineCap: .round, lineJoin: .round))

        guard aiming else { return }

        // 搭在弦上的箭
        let arrowLen = h * 0.82
        let tip = CGPoint(x: nock.x + arrowLen * ux, y: nock.y + arrowLen * uy)
        var shaft = Path()
        shaft.move(to: nock)
        shaft.addLine(to: tip)
        context.stroke(shaft, with: .color(Color(red: 0.30, green: 0.18, blue: 0.08)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.11), lineCap: .round))

        // 箭头
        let headLen = arrowLen * 0.22
        let spread = 0.46
        let back = angle + Double.pi
        var head = Path()
        head.move(to: CGPoint(x: tip.x + headLen * CGFloat(cos(back - spread)),
                              y: tip.y + headLen * CGFloat(sin(back - spread))))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x + headLen * CGFloat(cos(back + spread)),
                                 y: tip.y + headLen * CGFloat(sin(back + spread))))
        context.stroke(head, with: .color(Color(red: 0.24, green: 0.23, blue: 0.23)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.11), lineCap: .round, lineJoin: .round))

        // 尾羽（力度越大越张开一点）
        let fletchBase = CGPoint(x: nock.x + arrowLen * 0.17 * ux, y: nock.y + arrowLen * 0.17 * uy)
        let fw = max(2.6, w * 0.22) * (0.85 + 0.30 * power)
        var fletch = Path()
        fletch.move(to: fletchBase)
        fletch.addLine(to: CGPoint(x: fletchBase.x - uy * fw - ux * fw * 0.95,
                                   y: fletchBase.y + ux * fw - uy * fw * 0.95))
        fletch.move(to: fletchBase)
        fletch.addLine(to: CGPoint(x: fletchBase.x + uy * fw - ux * fw * 0.95,
                                   y: fletchBase.y - ux * fw - uy * fw * 0.95))
        context.stroke(fletch, with: .color(Color(red: 0.80, green: 0.35, blue: 0.18)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.10), lineCap: .round))
    }

    private func drawArrow(context: inout GraphicsContext, size: CGSize) {
        guard let p = arrowPosition else { return }
        let pt = convert(p, size)
        let len = size.width * 0.095
        let ux = CGFloat(cos(arrowAngle))
        let uy = CGFloat(sin(arrowAngle))
        let tail = CGPoint(x: pt.x - ux * len, y: pt.y - uy * len)

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: pt)
        context.stroke(shaft, with: .color(Color(red: 0.27, green: 0.16, blue: 0.07)),
                       style: StrokeStyle(lineWidth: max(2.4, size.width * 0.010), lineCap: .round))

        // 箭头
        let headLen = len * 0.32
        let spread = 0.48
        let left = CGPoint(x: pt.x - headLen * CGFloat(cos(arrowAngle - spread)),
                           y: pt.y - headLen * CGFloat(sin(arrowAngle - spread)))
        let right = CGPoint(x: pt.x - headLen * CGFloat(cos(arrowAngle + spread)),
                            y: pt.y - headLen * CGFloat(sin(arrowAngle + spread)))
        var head = Path()
        head.move(to: left)
        head.addLine(to: pt)
        head.addLine(to: right)
        context.stroke(head, with: .color(Color(red: 0.27, green: 0.16, blue: 0.07)),
                       style: StrokeStyle(lineWidth: max(2.4, size.width * 0.010), lineCap: .round))

        // 尾羽
        let fletchBase = CGPoint(x: tail.x + ux * len * 0.12, y: tail.y + uy * len * 0.12)
        var fletch = Path()
        fletch.move(to: fletchBase)
        fletch.addLine(to: CGPoint(x: tail.x - uy * size.width * 0.012,
                                   y: tail.y + ux * size.width * 0.012))
        fletch.move(to: fletchBase)
        fletch.addLine(to: CGPoint(x: tail.x + uy * size.width * 0.012,
                                   y: tail.y - ux * size.width * 0.012))
        context.stroke(fletch, with: .color(Color(red: 0.80, green: 0.35, blue: 0.18)),
                       style: StrokeStyle(lineWidth: max(1.5, size.width * 0.006), lineCap: .round))
    }

    private func drawHitMarker(context: inout GraphicsContext, size: CGSize) {
        guard let marker = hitMarker else { return }
        let pt = convert(marker, size)
        let radius = size.width * 0.035
        let circle = CGRect(x: pt.x - radius, y: pt.y - radius,
                            width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: circle), with: .color(Color.white.opacity(0.75)))
        context.stroke(Path(ellipseIn: circle), with: .color(Color.red.opacity(0.85)), lineWidth: 2)

        var burst = Path()
        for i in 0..<8 {
            let angle = Double(i) * Double.pi / 4.0
            let inner = radius * 0.45
            let outer = radius * 1.35
            burst.move(to: CGPoint(x: pt.x + CGFloat(cos(angle)) * inner,
                                   y: pt.y + CGFloat(sin(angle)) * inner))
            burst.addLine(to: CGPoint(x: pt.x + CGFloat(cos(angle)) * outer,
                                      y: pt.y + CGFloat(sin(angle)) * outer))
        }
        context.stroke(burst, with: .color(Color(red: 0.88, green: 0.22, blue: 0.14)),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
}
