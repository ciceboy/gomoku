import SwiftUI

/// 弓箭战场画布：双方角色、障碍、预瞄轨迹、飞行箭与命中效果
struct ArcheryBoardView: View {
    let state: ArcheryMatchState
    let mySide: ArcherySide
    let arrowPosition: ArcheryPoint?
    let arrowAngle: Double
    let hitMarker: ArcheryPoint?
    let hitSide: ArcherySide?
    let previewPoints: [ArcheryPoint]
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
        drawPreview(context: &context, size: size)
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

        // 弓
        let facingRight = side == .host
        let bowX = facingRight ? cx + w * 0.46 : cx - w * 0.46
        let bowCenter = CGPoint(x: bowX, y: top + h * 0.42)
        let bowRadius = h * 0.22
        var bow = Path()
        if facingRight {
            bow.addArc(center: bowCenter, radius: bowRadius,
                       startAngle: .degrees(-65), endAngle: .degrees(65), clockwise: false)
        } else {
            bow.addArc(center: bowCenter, radius: bowRadius,
                       startAngle: .degrees(115), endAngle: .degrees(245), clockwise: false)
        }
        context.stroke(bow, with: .color(Color(red: 0.34, green: 0.20, blue: 0.10)),
                       style: StrokeStyle(lineWidth: max(2, w * 0.055), lineCap: .round))

        // 弓弦
        let angleTop = facingRight ? -65.0 : 245.0
        let angleBottom = facingRight ? 65.0 : 115.0
        let topPoint = CGPoint(x: bowCenter.x + bowRadius * CGFloat(cos(angleTop * .pi / 180)),
                               y: bowCenter.y + bowRadius * CGFloat(sin(angleTop * .pi / 180)))
        let bottomPoint = CGPoint(x: bowCenter.x + bowRadius * CGFloat(cos(angleBottom * .pi / 180)),
                                  y: bowCenter.y + bowRadius * CGFloat(sin(angleBottom * .pi / 180)))
        var string = Path()
        string.move(to: topPoint)
        string.addLine(to: bottomPoint)
        context.stroke(string, with: .color(Color.black.opacity(0.45)), lineWidth: 1)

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

        // 命中闪烁
        if hitSide == side {
            let flashRect = body.insetBy(dx: -w * 0.15, dy: -h * 0.04)
            context.fill(Path(roundedRect: flashRect, cornerRadius: w * 0.2),
                         with: .color(Color.white.opacity(0.35)))
            context.stroke(Path(ellipseIn: flashRect), with: .color(Color.red.opacity(0.75)), lineWidth: 2.5)
        }
    }

    private func drawPreview(context: inout GraphicsContext, size: CGSize) {
        guard previewPoints.count > 1 else { return }
        let dotRadius = max(1.6, size.width * 0.006)
        for (i, p) in previewPoints.enumerated() where i % 4 == 0 {
            let pt = convert(p, size)
            let r = CGRect(x: pt.x - dotRadius, y: pt.y - dotRadius,
                           width: dotRadius * 2, height: dotRadius * 2)
            context.fill(Path(ellipseIn: r), with: .color(Color.white.opacity(0.88)))
        }
    }

    private func drawArrow(context: inout GraphicsContext, size: CGSize) {
        guard let p = arrowPosition else { return }
        let pt = convert(p, size)
        let len = size.width * 0.075
        let ux = CGFloat(cos(arrowAngle))
        let uy = CGFloat(sin(arrowAngle))
        let tail = CGPoint(x: pt.x - ux * len, y: pt.y - uy * len)

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: pt)
        context.stroke(shaft, with: .color(Color(red: 0.27, green: 0.16, blue: 0.07)),
                       style: StrokeStyle(lineWidth: max(2, size.width * 0.008), lineCap: .round))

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
                       style: StrokeStyle(lineWidth: max(2, size.width * 0.008), lineCap: .round))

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
