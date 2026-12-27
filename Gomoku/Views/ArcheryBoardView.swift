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
    /// 本局已过秒数，用于计算运动障碍的当前位置
    let obstacleTime: Double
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
        let groundTop = convert(ArcheryPoint(x: 0, y: ArcheryArena.groundY), size).y
        for obstacle in state.obstacles {
            let r = rect(obstacle.rect(at: obstacleTime), size)
            let radius = min(5, r.width * 0.22)
            let path = Path(roundedRect: r, cornerRadius: radius)

            // 悬浮小箱在地面的淡投影（先画，避免盖住箱体）
            if obstacle.kind == .floating {
                let sw = r.width * 0.85
                let sh = max(2.0, r.height * 0.10)
                let shadow = CGRect(x: r.midX - sw / 2, y: groundTop + 3, width: sw, height: sh)
                context.fill(Path(ellipseIn: shadow), with: .color(Color.black.opacity(0.12)))
            }

            let fillColor: Color
            let edgeColor: Color
            switch obstacle.kind {
            case .ground:
                fillColor = Color(red: 0.66, green: 0.46, blue: 0.27)
                edgeColor = Color(red: 0.30, green: 0.19, blue: 0.10).opacity(0.75)
            case .hanging:
                fillColor = Color(red: 0.60, green: 0.42, blue: 0.26)
                edgeColor = Color(red: 0.28, green: 0.18, blue: 0.10).opacity(0.80)
            case .floating:
                fillColor = Color(red: 0.79, green: 0.61, blue: 0.41)
                edgeColor = Color(red: 0.38, green: 0.25, blue: 0.13).opacity(0.75)
            }

            // 悬浮小箱外圈柔光
            if obstacle.kind == .floating {
                let glow = Path(roundedRect: r.insetBy(dx: -2.5, dy: -2.5), cornerRadius: radius + 2)
                context.stroke(glow, with: .color(Color(red: 1.0, green: 0.93, blue: 0.72).opacity(0.60)),
                               lineWidth: 2.5)
            }

            context.fill(path, with: .color(fillColor))
            context.stroke(path, with: .color(edgeColor), lineWidth: 1.6)

            // 顶部吊箱：两条吊绳（上端固定在顶部锚点，下端随箱体摆动而倾斜）+ 绳结
            if obstacle.kind == .hanging {
                let anchorX = rect(obstacle.rect, size).midX
                var rope = Path()
                rope.move(to: CGPoint(x: anchorX - r.width * 0.24, y: 0))
                rope.addLine(to: CGPoint(x: r.midX - r.width * 0.24, y: r.minY))
                rope.move(to: CGPoint(x: anchorX + r.width * 0.24, y: 0))
                rope.addLine(to: CGPoint(x: r.midX + r.width * 0.24, y: r.minY))
                context.stroke(rope, with: .color(Color(red: 0.38, green: 0.27, blue: 0.16).opacity(0.75)),
                               lineWidth: 1.3)
                let knotW: CGFloat = 4
                let knot = CGRect(x: r.midX - knotW / 2, y: r.minY - knotW / 2, width: knotW, height: knotW)
                context.fill(Path(ellipseIn: knot), with: .color(Color(red: 0.33, green: 0.23, blue: 0.13)))
            }

            // 顶部高光
            var highlight = Path()
            highlight.move(to: CGPoint(x: r.minX + radius + 1, y: r.minY + 2.2))
            highlight.addLine(to: CGPoint(x: r.maxX - radius - 1, y: r.minY + 2.2))
            context.stroke(highlight, with: .color(Color.white.opacity(0.30)), lineWidth: 1.4)

            // 竖向木板缝
            if r.width > 18 {
                var seams = Path()
                for f in [CGFloat(0.34), CGFloat(0.67)] {
                    let sx = r.minX + r.width * f
                    seams.move(to: CGPoint(x: sx, y: r.minY + 3))
                    seams.addLine(to: CGPoint(x: sx, y: r.maxY - 3))
                }
                context.stroke(seams, with: .color(Color.black.opacity(0.13)), lineWidth: 1)
            }

            // 斜向木纹
            var grain = Path()
            grain.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.maxY - r.height * 0.20))
            grain.addLine(to: CGPoint(x: r.minX + r.width * 0.88, y: r.minY + r.height * 0.20))
            context.stroke(grain, with: .color(Color.black.opacity(0.07)), lineWidth: 1)

            // 四角钉子
            let nailR = max(0.9, min(1.4, r.width * 0.035))
            var nails = Path()
            for nx in [r.minX + radius * 0.8 + 1.2, r.maxX - radius * 0.8 - 1.2] {
                for ny in [r.minY + 3.4, r.maxY - 3.4] {
                    nails.addEllipse(in: CGRect(x: nx - nailR, y: ny - nailR,
                                                width: nailR * 2, height: nailR * 2))
                }
            }
            context.fill(nails, with: .color(Color(red: 0.25, green: 0.17, blue: 0.10).opacity(0.55)))
        }
    }

    /// 火柴人射手：圆头 + 细线躯干、手臂与腿，持弓站立
    private func drawArcher(context: inout GraphicsContext, size: CGSize, side: ArcherySide) {
        let body = rect(ArcheryArena.bodyRect(of: side), size)
        let cx = body.midX
        let w = body.width
        let h = body.height
        let top = body.minY
        let bottom = body.maxY
        let facing: CGFloat = side == .host ? 1 : -1

        let coat = side == .host
            ? Color(red: 0.80, green: 0.23, blue: 0.16)
            : Color(red: 0.16, green: 0.36, blue: 0.64)
        let coatDark = side == .host
            ? Color(red: 0.45, green: 0.11, blue: 0.08)
            : Color(red: 0.08, green: 0.18, blue: 0.36)
        let skin = Color(red: 0.98, green: 0.84, blue: 0.68)
        let lineMain = max(2.2, h * 0.040)
        let lineLimb = max(1.9, h * 0.032)

        // 地面小影子
        let shadowW = w * 1.5
        let shadowH = max(2.2, h * 0.06)
        let shadowRect = CGRect(x: cx - shadowW / 2, y: bottom - shadowH * 0.55,
                                width: shadowW, height: shadowH)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.20)))

        // 关节位置
        let headCenter = CGPoint(x: cx + facing * w * 0.05, y: top + h * 0.115)
        let headRadius = h * 0.105
        let shoulder = CGPoint(x: cx + facing * w * 0.05, y: top + h * 0.30)
        let hip = CGPoint(x: cx, y: bottom - h * 0.42)
        let footFront = CGPoint(x: cx + facing * w * 0.34, y: bottom)
        let footBack = CGPoint(x: cx - facing * w * 0.30, y: bottom)

        // 腿与脚
        var legs = Path()
        legs.move(to: hip)
        legs.addLine(to: footFront)
        legs.move(to: hip)
        legs.addLine(to: footBack)
        var feet = Path()
        feet.move(to: footFront)
        feet.addLine(to: CGPoint(x: footFront.x + facing * w * 0.26, y: bottom))
        feet.move(to: footBack)
        feet.addLine(to: CGPoint(x: footBack.x + facing * w * 0.20, y: bottom))
        let limbStyle = StrokeStyle(lineWidth: lineLimb, lineCap: .round, lineJoin: .round)
        // 腿：深色描边 + 阵营色
        context.stroke(legs, with: .color(coatDark), style: limbStyle)
        context.stroke(feet, with: .color(coatDark), style: limbStyle)
        context.stroke(legs, with: .color(coat.opacity(0.92)),
                       style: StrokeStyle(lineWidth: max(1.2, lineLimb * 0.45), lineCap: .round, lineJoin: .round))

        // 躯干（略微前倾）
        var torso = Path()
        torso.move(to: shoulder)
        torso.addLine(to: hip)
        context.stroke(torso, with: .color(coatDark),
                       style: StrokeStyle(lineWidth: lineMain + 1.8, lineCap: .round))
        context.stroke(torso, with: .color(coat),
                       style: StrokeStyle(lineWidth: lineMain, lineCap: .round))

        // 腰带
        let beltCenter = CGPoint(x: (shoulder.x + hip.x) / 2 + facing * w * 0.02,
                                 y: hip.y - h * 0.05)
        var belt = Path()
        belt.move(to: CGPoint(x: beltCenter.x - w * 0.20, y: beltCenter.y))
        belt.addLine(to: CGPoint(x: beltCenter.x + w * 0.20, y: beltCenter.y))
        context.stroke(belt, with: .color(Color(red: 0.95, green: 0.80, blue: 0.38)),
                       style: StrokeStyle(lineWidth: max(1.8, lineLimb * 0.85), lineCap: .round))

        // 头（卡通圆头）
        let headRect = CGRect(x: headCenter.x - headRadius, y: headCenter.y - headRadius,
                              width: headRadius * 2, height: headRadius * 2)
        context.fill(Path(ellipseIn: headRect), with: .color(skin))
        context.stroke(Path(ellipseIn: headRect), with: .color(coatDark),
                       lineWidth: max(1.3, h * 0.022))

        // 头巾（顶部弧线）
        var cap = Path()
        cap.addArc(center: headCenter, radius: headRadius * 0.98,
                   startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
        context.stroke(cap, with: .color(coat),
                       style: StrokeStyle(lineWidth: max(2.0, headRadius * 0.50), lineCap: .round))

        // 头巾飘带（向后飘）
        let bandBack = CGPoint(x: headCenter.x - facing * headRadius * 0.85,
                               y: headCenter.y - headRadius * 0.15)
        var ribbon = Path()
        ribbon.move(to: bandBack)
        ribbon.addLine(to: CGPoint(x: bandBack.x - facing * w * 0.42,
                                   y: bandBack.y + headRadius * 0.30))
        ribbon.move(to: bandBack)
        ribbon.addLine(to: CGPoint(x: bandBack.x - facing * w * 0.34,
                                   y: bandBack.y + headRadius * 0.95))
        context.stroke(ribbon, with: .color(coat),
                       style: StrokeStyle(lineWidth: max(1.4, lineLimb * 0.55), lineCap: .round))

        // 眼睛（朝向对方）
        let eyeR = max(1.0, headRadius * 0.16)
        let eyeCenter = CGPoint(x: headCenter.x + facing * headRadius * 0.38,
                                y: headCenter.y + headRadius * 0.05)
        context.fill(Path(ellipseIn: CGRect(x: eyeCenter.x - eyeR, y: eyeCenter.y - eyeR,
                                            width: eyeR * 2, height: eyeR * 2)),
                     with: .color(Color(red: 0.20, green: 0.14, blue: 0.10)))

        // 手臂、弓与搭在弦上的箭
        drawBowAndArrow(context: &context, side: side, body: body, shoulder: shoulder,
                        lineLimb: lineLimb, coat: coat, coatDark: coatDark)

        // 命中闪烁
        if hitSide == side {
            let flashRect = body.insetBy(dx: -w * 0.35, dy: -h * 0.08)
            let flashPath = Path(roundedRect: flashRect, cornerRadius: 8)
            context.fill(flashPath, with: .color(Color.white.opacity(0.32)))
            context.stroke(flashPath, with: .color(Color.red.opacity(0.75)), lineWidth: 2.0)
        }
    }

    /// 绘制射手的手臂、木弓、弓弦与（拉弓时）搭在弦上的箭
    private func drawBowAndArrow(context: inout GraphicsContext, side: ArcherySide, body: CGRect,
                                 shoulder: CGPoint, lineLimb: CGFloat,
                                 coat: Color, coatDark: Color) {
        let w = body.width
        let h = body.height
        let facing: CGFloat = side == .host ? 1 : -1
        let grip = CGPoint(x: body.midX + facing * w * 0.86, y: body.minY + h * 0.44)

        let aiming = side == mySide && aimAngle != nil
        let angle: Double = aiming ? (aimAngle ?? 0.0) : (side == .host ? 0.0 : Double.pi)
        let power: CGFloat = aiming ? CGFloat(min(max(aimPower, 0), 1)) : 0
        let radius = h * 0.22
        let halfSpan = 56.0 * Double.pi / 180.0
        let ux = CGFloat(cos(angle))
        let uy = CGFloat(sin(angle))

        // 弓弦几何：弦中点随力度向反方向拉回
        let restDist = radius * CGFloat(cos(halfSpan))
        let nockDist = restDist - power * radius * 0.62
        let nock = CGPoint(x: grip.x + nockDist * ux, y: grip.y + nockDist * uy)

        // 持弓手臂：肩 → 肘 → 握把
        let bowElbow = CGPoint(x: (shoulder.x + grip.x) / 2 + facing * w * 0.10,
                               y: (shoulder.y + grip.y) / 2 + h * 0.06)
        var bowArm = Path()
        bowArm.move(to: shoulder)
        bowArm.addLine(to: bowElbow)
        bowArm.addLine(to: grip)

        // 另一只手臂：拉弓时拉弦到弦位，否则自然垂在身旁
        var stringArm = Path()
        if aiming {
            let drawElbow = CGPoint(x: (shoulder.x + nock.x) / 2 - facing * w * 0.10,
                                    y: (shoulder.y + nock.y) / 2 + h * 0.08)
            stringArm.move(to: shoulder)
            stringArm.addLine(to: drawElbow)
            stringArm.addLine(to: nock)
        } else {
            let elbow = CGPoint(x: shoulder.x - facing * w * 0.30, y: shoulder.y + h * 0.20)
            let hand = CGPoint(x: shoulder.x - facing * w * 0.42, y: shoulder.y + h * 0.36)
            stringArm.move(to: shoulder)
            stringArm.addLine(to: elbow)
            stringArm.addLine(to: hand)
        }

        for arm in [bowArm, stringArm] {
            context.stroke(arm, with: .color(coatDark),
                           style: StrokeStyle(lineWidth: lineLimb + 1.4, lineCap: .round, lineJoin: .round))
            context.stroke(arm, with: .color(coat),
                           style: StrokeStyle(lineWidth: lineLimb, lineCap: .round, lineJoin: .round))
        }

        // 弓身弧线：朝射击方向鼓起
        let segments = 18
        var bow = Path()
        for i in 0...segments {
            let a = angle - halfSpan + (2 * halfSpan) * Double(i) / Double(segments)
            let pt = CGPoint(x: grip.x + radius * CGFloat(cos(a)),
                             y: grip.y + radius * CGFloat(sin(a)))
            if i == 0 { bow.move(to: pt) } else { bow.addLine(to: pt) }
        }
        // 深色底 + 木色弓身
        context.stroke(bow, with: .color(Color(red: 0.26, green: 0.15, blue: 0.07)),
                       style: StrokeStyle(lineWidth: max(3.2, w * 0.24), lineCap: .round, lineJoin: .round))
        context.stroke(bow, with: .color(Color(red: 0.62, green: 0.38, blue: 0.18)),
                       style: StrokeStyle(lineWidth: max(2.0, w * 0.15), lineCap: .round, lineJoin: .round))
        // 弓身高光
        let hlA = angle - halfSpan * 0.35
        let hlB = angle + halfSpan * 0.35
        var hl = Path()
        hl.move(to: CGPoint(x: grip.x + radius * CGFloat(cos(hlA)), y: grip.y + radius * CGFloat(sin(hlA))))
        hl.addLine(to: CGPoint(x: grip.x + radius * CGFloat(cos(hlB)), y: grip.y + radius * CGFloat(sin(hlB))))
        context.stroke(hl, with: .color(Color(red: 0.86, green: 0.65, blue: 0.38).opacity(0.75)),
                       style: StrokeStyle(lineWidth: max(1.2, w * 0.07), lineCap: .round))

        // 弓梢
        let endA = angle - halfSpan
        let endB = angle + halfSpan
        let tipA = CGPoint(x: grip.x + radius * CGFloat(cos(endA)), y: grip.y + radius * CGFloat(sin(endA)))
        let tipB = CGPoint(x: grip.x + radius * CGFloat(cos(endB)), y: grip.y + radius * CGFloat(sin(endB)))
        let tipR = max(1.4, w * 0.09)
        for tipPoint in [tipA, tipB] {
            let dot = CGRect(x: tipPoint.x - tipR, y: tipPoint.y - tipR, width: tipR * 2, height: tipR * 2)
            context.fill(Path(ellipseIn: dot), with: .color(Color(red: 0.30, green: 0.18, blue: 0.08)))
        }

        // 弓弦（拉弓时被拉成折线并变亮）
        var string = Path()
        string.move(to: tipA)
        string.addLine(to: nock)
        string.addLine(to: tipB)
        context.stroke(string, with: .color(Color(red: 0.18, green: 0.15, blue: 0.12).opacity(aiming ? 0.80 : 0.65)),
                       style: StrokeStyle(lineWidth: max(1.2, w * 0.055), lineCap: .round, lineJoin: .round))

        guard aiming else { return }

        // 搭在弦上的箭
        let arrowLen = h * 0.60
        let tip = CGPoint(x: nock.x + arrowLen * ux, y: nock.y + arrowLen * uy)
        var shaft = Path()
        shaft.move(to: nock)
        shaft.addLine(to: tip)
        context.stroke(shaft, with: .color(Color(red: 0.30, green: 0.18, blue: 0.08)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.10), lineCap: .round))

        // 金属箭头
        let headLen = arrowLen * 0.20
        let spread = 0.46
        let back = angle + Double.pi
        var head = Path()
        head.move(to: CGPoint(x: tip.x + headLen * CGFloat(cos(back - spread)),
                              y: tip.y + headLen * CGFloat(sin(back - spread))))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x + headLen * CGFloat(cos(back + spread)),
                                 y: tip.y + headLen * CGFloat(sin(back + spread))))
        head.closeSubpath()
        context.fill(head, with: .color(Color(red: 0.42, green: 0.43, blue: 0.46)))
        context.stroke(head, with: .color(Color(red: 0.22, green: 0.22, blue: 0.24)),
                       style: StrokeStyle(lineWidth: max(1.0, w * 0.05), lineCap: .round, lineJoin: .round))

        // 双色尾羽（红 + 米白）
        let fletchBase = CGPoint(x: nock.x + arrowLen * 0.17 * ux, y: nock.y + arrowLen * 0.17 * uy)
        let fw = max(2.8, w * 0.22) * (0.85 + 0.30 * power)
        var fletchBack = Path()
        fletchBack.move(to: fletchBase)
        fletchBack.addLine(to: CGPoint(x: fletchBase.x - uy * fw - ux * fw * 0.95,
                                       y: fletchBase.y + ux * fw - uy * fw * 0.95))
        var fletchFront = Path()
        fletchFront.move(to: fletchBase)
        fletchFront.addLine(to: CGPoint(x: fletchBase.x + uy * fw - ux * fw * 0.95,
                                        y: fletchBase.y - ux * fw - uy * fw * 0.95))
        context.stroke(fletchBack, with: .color(Color(red: 0.82, green: 0.28, blue: 0.20)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.10), lineCap: .round))
        context.stroke(fletchFront, with: .color(Color(red: 0.96, green: 0.91, blue: 0.80)),
                       style: StrokeStyle(lineWidth: max(1.8, w * 0.10), lineCap: .round))
    }

    private func drawArrow(context: inout GraphicsContext, size: CGSize) {
        guard let p = arrowPosition else { return }
        let pt = convert(p, size)
        let len = size.width * 0.062
        let ux = CGFloat(cos(arrowAngle))
        let uy = CGFloat(sin(arrowAngle))
        let tail = CGPoint(x: pt.x - ux * len, y: pt.y - uy * len)

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: pt)
        context.stroke(shaft, with: .color(Color(red: 0.27, green: 0.16, blue: 0.07)),
                       style: StrokeStyle(lineWidth: max(2.4, size.width * 0.010), lineCap: .round))

        // 箭头
        let headLen = len * 0.30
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
