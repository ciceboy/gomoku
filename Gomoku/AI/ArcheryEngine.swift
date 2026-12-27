import Foundation

/// 弓箭场地与角色碰撞体（逻辑坐标：宽 1.0、高 1.4，原点左上，y 向下为正）
enum ArcheryArena {
    static let width: Double = 1.0
    static let height: Double = 1.4
    static let groundY: Double = 1.30
    static let gravity: Double = 3.2

    /// 左侧（主机/玩家）站位与受击框（火柴人，体型很小，脚底贴地）
    static let leftBody = ArcheryRect(x: 0.066, y: 1.12, width: 0.048, height: 0.18)
    /// 右侧（客机/AI）站位与受击框
    static let rightBody = ArcheryRect(x: 0.886, y: 1.12, width: 0.048, height: 0.18)

    static let leftSpawn = ArcheryPoint(x: 0.148, y: 1.21)
    static let rightSpawn = ArcheryPoint(x: 0.852, y: 1.21)

    static func bodyRect(of side: ArcherySide) -> ArcheryRect {
        side == .host ? leftBody : rightBody
    }

    static func spawnPoint(of side: ArcherySide) -> ArcheryPoint {
        side == .host ? leftSpawn : rightSpawn
    }
}

/// 弹道与碰撞
enum ArcheryEngine {
    static let dt: Double = 1.0 / 240.0
    static let sampleEvery = 4
    static let maxFlightTime: Double = 3.6

    /// 最大拉弓距离（场地逻辑单位），对应满力
    static let maxPull: Double = 0.55

    /// 拖动长度对应的力度（0~1）
    static func dragPower(dragX: Double, dragY: Double) -> Double {
        min(hypot(dragX, dragY) / maxPull, 1.0)
    }

    /// 根据拖动向量（场地逻辑坐标里按住后的位移）生成发射速度：方向与拖动相反，拉得越远越快
    static func makeShot(dragX: Double, dragY: Double) -> ArcheryShot? {
        let length = hypot(dragX, dragY)
        guard length > 0.035 else { return nil }
        let power = dragPower(dragX: dragX, dragY: dragY)
        let speed = 1.30 + power * 1.70   // 1.30 ~ 3.00
        let dirX = -dragX / length
        let dirY = -dragY / length
        return ArcheryShot(vx: dirX * speed, vy: dirY * speed)
    }

    /// 给定仰角（相对水平向上）与初速生成速度
    static func angledShot(side: ArcherySide, angleDegrees: Double, speed: Double) -> ArcheryShot {
        let rad = angleDegrees * Double.pi / 180.0
        let sign = side == .host ? 1.0 : -1.0
        return ArcheryShot(vx: sign * cos(rad) * speed, vy: -sin(rad) * speed)
    }

    /// 模拟一次射击；障碍位置按 launchTime + 飞行耗时实时推进（真动态碰撞）
    static func simulate(shot: ArcheryShot, shooter: ArcherySide,
                         obstacles: [ArcheryObstacle],
                         launchTime: Double = 0,
                         maxTime: Double = maxFlightTime) -> ArcherySimulation {
        let start = ArcheryArena.spawnPoint(of: shooter)
        let target = ArcheryArena.bodyRect(of: shooter.opposite)
        let maxSteps = max(1, Int(maxTime / dt))
        // 只有存在运动障碍时才在每步计算时间位置，静止障碍走快速路径
        let hasMotion = obstacles.contains { $0.motion != nil }

        var x = start.x
        var y = start.y
        var vx = shot.vx
        var vy = shot.vy
        var t = 0.0
        var path: [ArcheryPoint] = [start]
        var outcome: ArcheryOutcome = .timeout

        for step in 1...maxSteps {
            x += vx * dt
            y += vy * dt
            vy += ArcheryArena.gravity * dt
            t += dt

            let p = ArcheryPoint(x: x, y: y)

            // 命中对方
            if target.contains(p) {
                append(p, to: &path)
                outcome = .hitTarget(p)
                return ArcherySimulation(path: path, outcome: outcome, duration: t)
            }
            // 撞到障碍（按当前时刻取障碍位置）
            let worldTime = launchTime + t
            let blocked = hasMotion
                ? obstacles.contains(where: { $0.rect(at: worldTime).contains(p) })
                : obstacles.contains(where: { $0.rect.contains(p) })
            if blocked {
                append(p, to: &path)
                outcome = .hitObstacle(p)
                return ArcherySimulation(path: path, outcome: outcome, duration: t)
            }
            // 落地
            if y >= ArcheryArena.groundY {
                let g = ArcheryPoint(x: x, y: ArcheryArena.groundY)
                append(g, to: &path)
                outcome = .ground(g)
                return ArcherySimulation(path: path, outcome: outcome, duration: t)
            }
            // 飞出场地
            if x < -0.15 || x > ArcheryArena.width + 0.15 || y < -0.30 || y > ArcheryArena.height + 0.25 {
                append(p, to: &path)
                outcome = .outOfBounds
                return ArcherySimulation(path: path, outcome: outcome, duration: t)
            }

            if step % sampleEvery == 0 {
                path.append(p)
            }
        }
        return ArcherySimulation(path: path, outcome: .timeout, duration: maxTime)
    }

    private static func append(_ p: ArcheryPoint, to path: inout [ArcheryPoint]) {
        if let last = path.last, last.x == p.x, last.y == p.y { return }
        path.append(p)
    }

    /// 该弹道是否命中对方（供 AI 与障碍可达性验证使用）
    static func isHit(_ shot: ArcheryShot, shooter: ArcherySide,
                      obstacles: [ArcheryObstacle], launchTime: Double = 0) -> Bool {
        if case .hitTarget = simulate(shot: shot, shooter: shooter,
                                      obstacles: obstacles, launchTime: launchTime).outcome {
            return true
        }
        return false
    }

    /// 无障碍时能命中对方的弹道逐帧路径，供「每个障碍都必须真能拦箭」校验
    static let effectivePaths: [[(time: Double, point: ArcheryPoint)]] = makeEffectivePaths()

    private static func makeEffectivePaths() -> [[(time: Double, point: ArcheryPoint)]] {
        var paths: [[(time: Double, point: ArcheryPoint)]] = []
        let start = ArcheryArena.leftSpawn
        let target = ArcheryArena.rightBody
        let steps = max(1, Int(maxFlightTime / dt))
        for i in 0..<15 {
            let angle = 10.0 + Double(i) * 4.5
            for j in 0..<9 {
                let speed = 1.50 + Double(j) * 0.18
                let shot = angledShot(side: .host, angleDegrees: angle, speed: speed)
                var x = start.x, y = start.y
                var vx = shot.vx, vy = shot.vy, t = 0.0
                var pts: [(time: Double, point: ArcheryPoint)] = []
                for _ in 1...steps {
                    x += vx * dt
                    y += vy * dt
                    vy += ArcheryArena.gravity * dt
                    t += dt
                    let p = ArcheryPoint(x: x, y: y)
                    pts.append((t, p))
                    if target.contains(p) {
                        paths.append(pts)
                        break
                    }
                    if y >= ArcheryArena.groundY || x < -0.15 ||
                       x > ArcheryArena.width + 0.15 || y < -0.30 ||
                       y > ArcheryArena.height + 0.25 {
                        break
                    }
                }
            }
        }
        return paths
    }
}

/// 16 种镜像布局模板：每种都覆盖中线、左右对称，叠加模板内扰动与动态运动
enum ArcheryLayoutPattern: Int, CaseIterable {
    case centralFort = 0          // 中央堡垒：中线高墙 + 外侧矮箱
    case skyGate = 1              // 天门：中线吊箱 + 两侧地面箱
    case twinPillarGate = 2       // 双柱窄门：中线高墙 + 贴近中线的一对高柱
    case centralTower = 3         // 中央高塔：中线超高墙 + 外侧悬浮箱
    case centralStack = 4         // 中央双层：中线地面箱 + 中线悬浮箱叠放
    case ascendingSteps = 5       // 递增阶梯：由内向外逐渐升高
    case descendingSteps = 6      // 递减阶梯：由内向外逐渐降低
    case equalTwinPillars = 7     // 等高双柱：中线悬浮箱 + 两侧等高柱
    case threeTierStagger = 8     // 三段错落：地面 + 悬浮 + 吊箱
    case floatingArray = 9        // 悬浮阵：半空漂浮障碍群
    case hangingForest = 10       // 悬垂林：多个错落吊箱 + 中线地面箱
    case floatingLine = 11        // 半空一字：同高度悬浮排列
    case upperLowerClamp = 12     // 上下夹击：地面箱 + 对应吊箱夹击
    case threeLayerStage = 13     // 立体三层：地面 + 悬浮 + 吊箱同时出现
    case crossFire = 14           // 交叉火力：外侧高墙 + 内侧悬浮 + 中线吊箱
    case slantedCorridor = 15     // 斜向通道：由低到高引导弹道

    var displayName: String {
        switch self {
        case .centralFort: return "中央堡垒"
        case .skyGate: return "天门"
        case .twinPillarGate: return "双柱窄门"
        case .centralTower: return "中央高塔"
        case .centralStack: return "中央双层"
        case .ascendingSteps: return "递增阶梯"
        case .descendingSteps: return "递减阶梯"
        case .equalTwinPillars: return "等高双柱"
        case .threeTierStagger: return "三段错落"
        case .floatingArray: return "悬浮阵"
        case .hangingForest: return "悬垂林"
        case .floatingLine: return "半空一字"
        case .upperLowerClamp: return "上下夹击"
        case .threeLayerStage: return "立体三层"
        case .crossFire: return "交叉火力"
        case .slantedCorridor: return "斜向通道"
        }
    }

    /// 简单档只使用温和的三种模板，不含吊箱、不出现密集障碍
    /// 简单档温和模板：均为无吊箱、静止或缓慢移动的布局，形态差异明显
    static let gentlePatterns: Set<ArcheryLayoutPattern> = [
        .centralFort, .centralTower, .centralStack, .twinPillarGate, .ascendingSteps
    ]
}

/// 障碍布局生成器：16 种模板 + 模板内扰动 + 50 局指纹去重 + 每局中线必有障碍 + 镜像对称 + 动态运动
enum ArcheryObstacleFactory {
    /// 连续不重样的局数
    static let fingerprintHistoryLimit = 50
    /// 中线覆盖判定半径：只要障碍横向区间与 [0.5 - 0.03, 0.5 + 0.03] 有交集即视为覆盖中线
    static let centerTolerance = 0.03

    /// 生成一局障碍（纯函数：同 seed/round/attempt/difficulty 结果一致）
    static func generate(seed: Int, round: Int,
                         difficulty: ArcheryDifficulty?, attempt: Int = 0) -> [ArcheryObstacle] {
        generateWithPattern(seed: seed, round: round, difficulty: difficulty, attempt: attempt).obstacles
    }

    /// 当前难度允许的布局模板池（简单档用温和子集，其余按难度逐步开放，蓝牙使用全部）
    static func allowedPatterns(for difficulty: ArcheryDifficulty?) -> [ArcheryLayoutPattern] {
        if difficulty == .easy {
            return ArcheryLayoutPattern.allCases.filter { ArcheryLayoutPattern.gentlePatterns.contains($0) }
        }
        let maxPatterns = difficulty?.allowedPatternCount ?? ArcheryLayoutPattern.allCases.count
        return Array(ArcheryLayoutPattern.allCases.prefix(maxPatterns))
    }

    /// 同时返回模板，便于去重指纹与测试覆盖度
    static func generateWithPattern(seed: Int, round: Int,
                                    difficulty: ArcheryDifficulty?,
                                    attempt: Int = 0,
                                    preferredPattern: ArcheryLayoutPattern? = nil)
        -> (pattern: ArcheryLayoutPattern, obstacles: [ArcheryObstacle]) {
        var rng = ArcheryRandom(seed: seed &+ round &* 7919 &+ attempt &* 104_729)
        let patternPool = allowedPatterns(for: difficulty)
        let pattern: ArcheryLayoutPattern
        if let preferred = preferredPattern, patternPool.contains(preferred) {
            pattern = preferred
        } else {
            pattern = patternPool.randomElement(using: &rng) ?? .centralFort
        }

        let heightRange = difficulty?.groundHeightRange ?? (0.20...0.42)
        let widthRange = difficulty?.obstacleWidthRange ?? (0.050...0.080)
        let intensity = difficulty?.motionIntensity ?? 1.0
        let groundMotionChance = difficulty?.groundMotionChance ?? 0.35
        let countRange = difficulty?.obstacleCount ?? (3...5)
        let allowHanging = difficulty != .easy
        let allowFloating = difficulty != .easy

        // 逐轮放宽运动强度（保留障碍数量与模板多样性），避免频繁退化到固定兜底布局
        let relaxations = [1.0, 0.65, 0.0]
        for factor in relaxations {
            let roundIntensity = intensity * factor
            for _ in 0..<16 {
                var builder = Builder()
                build(pattern: pattern, builder: &builder, heightRange: heightRange,
                      widthRange: widthRange, intensity: roundIntensity,
                      groundMotionChance: groundMotionChance,
                      allowHanging: allowHanging, allowFloating: allowFloating,
                      rng: &rng)
                var list = builder.obstacles
                // 动态局最多「居中 + 1 对」以保证全时段可玩；静态宽松轮允许更高密度
                let maxCount = factor > 0 ? min(countRange.upperBound, 3) : countRange.upperBound
                if list.count > maxCount {
                    let centerItems = list.filter { coversCenter($0.rect) }
                    var rest = list.filter { !coversCenter($0.rect) }
                    while rest.count > max(0, maxCount - centerItems.count) {
                        rest.removeLast()
                    }
                    list = centerItems + rest
                    reindex(&list)
                }
                // 硬约束：任意时刻中线低弹道带必有障碍挡路；镜像对称且不出界；
                // 双方全时段可命中；且每个障碍都必须真能拦住可行弹道（无高空摆设）
                if coversCenterLowLaneAtAllTimes(list), mirrorsAtAllTimes(list),
                   inBoundsAtAllTimes(list), isPlayable(list), allObstaclesEffective(list) {
                    return (pattern, list)
                }
            }
        }

        // 兜底：中心线地面箱 + 一对镜像矮箱，静态但保证中线有障碍且双方可命中
        let fallback = fallbackLayout(widthRange: widthRange)
        return (pattern, fallback)
    }

    /// 布局指纹：量化每个障碍的类型/坐标/尺寸/运动，只捕捉肉眼可辨的差异
    static func fingerprint(pattern: ArcheryLayoutPattern, _ obstacles: [ArcheryObstacle]) -> String {
        let parts = obstacles.map { o -> String in
            let qx = Int((o.x * 100).rounded())
            let qy = Int((o.y * 100).rounded())
            let qw = Int((o.width * 100).rounded())
            let qh = Int((o.height * 100).rounded())
            let m: String
            if let motion = o.motion {
                let qa = Int((motion.amplitude * 100).rounded())
                let qp = Int((motion.period * 10).rounded())
                let qph = Int((motion.phase * 10).rounded())
                m = "\(motion.axis.rawValue)\(qa)_\(qp)_\(qph)"
            } else {
                m = "s"
            }
            return "\(o.kind.rawValue)_\(qx)_\(qy)_\(qw)_\(qh)_\(m)"
        }
        return "\(pattern.rawValue)|\(parts.joined(separator: ";"))"
    }

    // MARK: - 中线 / 镜像 / 边界 / 可玩性校验

    /// 静止基准下是否覆盖中线区域
    static func coversCenter(_ rect: ArcheryRect) -> Bool {
        rect.x <= 0.5 + centerTolerance && rect.maxX >= 0.5 - centerTolerance
    }

    /// 任意时刻都覆盖中线（只有垂直运动的居中障碍能满足，水平运动会偏离中线）
    static func coversCenterAtAllTimes(_ obstacles: [ArcheryObstacle]) -> Bool {
        let times = sampleTimes
        for t in times {
            if !obstacles.contains(where: { coversCenter($0.rect(at: t)) }) { return false }
        }
        return true
    }

    /// 低弹道带：发射点 y=1.21、人物受击 1.12~1.30，贴地平射经过中线时约在 y=1.16~1.25
    static let lowLaneTop = 1.16
    static let lowLaneBottom = 1.26

    /// 覆盖中线且下探到低弹道带，能挡住两人之间贴地平射的箭（避免低处空门）
    static func coversCenterLowLane(_ rect: ArcheryRect) -> Bool {
        coversCenter(rect) && rect.maxY >= lowLaneTop && rect.y <= lowLaneBottom
    }

    /// 任意时刻中线低弹道带都有障碍挡路
    static func coversCenterLowLaneAtAllTimes(_ obstacles: [ArcheryObstacle]) -> Bool {
        for t in sampleTimes {
            if !obstacles.contains(where: { coversCenterLowLane($0.rect(at: t)) }) { return false }
        }
        return true
    }

    /// 单个障碍是否至少能拦住一条「无障碍时可命中对方」的弹道
    /// 用于杜绝飘在弹道够不到的死区、纯装饰的高空障碍
    static func obstructsEffectivePath(_ obstacle: ArcheryObstacle) -> Bool {
        for path in ArcheryEngine.effectivePaths {
            for (t, p) in path {
                if obstacle.rect(at: t).contains(p) { return true }
            }
        }
        return false
    }

    /// 布局中每个障碍都必须真能拦箭，没有摆设
    static func allObstaclesEffective(_ obstacles: [ArcheryObstacle]) -> Bool {
        obstacles.allSatisfy { obstructsEffectivePath($0) }
    }

    /// 任意时刻都左右镜像对称
    static func mirrorsAtAllTimes(_ obstacles: [ArcheryObstacle]) -> Bool {
        let times = sampleTimes
        for t in times {
            for o in obstacles {
                let r = o.rect(at: t)
                let centerX = r.midX
                if abs(centerX - 0.5) < 0.0001 { continue }
                let mirrorX = 1 - r.x - r.width
                let hasPartner = obstacles.contains { p in
                    let pr = p.rect(at: t)
                    return abs(pr.x - mirrorX) < 0.0005 &&
                           abs(pr.y - r.y) < 0.0005 &&
                           abs(pr.width - r.width) < 0.0005 &&
                           abs(pr.height - r.height) < 0.0005 &&
                           p.kind == o.kind
                }
                if !hasPartner { return false }
            }
        }
        return true
    }

    /// 任意时刻障碍不出场地、不穿地、不压到人物
    static func inBoundsAtAllTimes(_ obstacles: [ArcheryObstacle]) -> Bool {
        for t in sampleTimes {
            for o in obstacles {
                let r = o.rect(at: t)
                if r.x < 0.16 || r.maxX > ArcheryArena.width - 0.02 { return false }
                if r.y < 0.02 || r.maxY > ArcheryArena.groundY + 0.001 { return false }
            }
        }
        return true
    }

    /// 多时刻采样覆盖：双方在每个时刻都存在可命中弹道，绝不出现死局
    static func isPlayable(_ obstacles: [ArcheryObstacle]) -> Bool {
        for t in sampleTimes {
            if !canHit(shooter: .host, obstacles: obstacles, at: t) ||
               !canHit(shooter: .guest, obstacles: obstacles, at: t) {
                return false
            }
        }
        return true
    }

    private static let sampleTimes: [Double] = [0.0, 0.65, 1.3, 1.95, 2.6, 3.25, 3.9, 4.55]

    private static func canHit(shooter: ArcherySide, obstacles: [ArcheryObstacle], at time: Double) -> Bool {
        // 粗网格 + 提前退出，保证生成阶段足够快
        var angle = 10.0
        while angle <= 76.0 {
            var speed = 1.50
            while speed <= 3.0 {
                let shot = ArcheryEngine.angledShot(side: shooter, angleDegrees: angle, speed: speed)
                if ArcheryEngine.isHit(shot, shooter: shooter, obstacles: obstacles, launchTime: time) {
                    return true
                }
                speed += 0.18
            }
            angle += 4.5
        }
        return false
    }

    private static func reindex(_ list: inout [ArcheryObstacle]) {
        for i in 0..<list.count {
            list[i] = ArcheryObstacle(id: i, x: list[i].x, y: list[i].y,
                                      width: list[i].width, height: list[i].height,
                                      kind: list[i].kind, motion: list[i].motion)
        }
    }

    private static func fallbackLayout(widthRange: ClosedRange<Double>) -> [ArcheryObstacle] {
        let cw = 0.08
        let center = ArcheryObstacle(id: 0, x: 0.5 - cw / 2, y: ArcheryArena.groundY - 0.28,
                                     width: cw, height: 0.28, kind: .ground, motion: nil)
        let w = 0.06
        let lx = 0.24
        let left = ArcheryObstacle(id: 1, x: lx, y: ArcheryArena.groundY - 0.18,
                                   width: w, height: 0.18, kind: .ground, motion: nil)
        let right = ArcheryObstacle(id: 2, x: 1 - lx - w, y: ArcheryArena.groundY - 0.18,
                                    width: w, height: 0.18, kind: .ground, motion: nil)
        return [center, left, right]
    }

    // MARK: - 布局构造器

    private struct Builder {
        var obstacles: [ArcheryObstacle] = []

        mutating func addCenter(kind: ArcheryObstacleKind, width: Double, height: Double,
                                y: Double, motion: ArcheryObstacleMotion?) {
            let safeMotion: ArcheryObstacleMotion?
            if let m = motion, m.axis == .vertical {
                safeMotion = m
            } else {
                safeMotion = nil
            }
            obstacles.append(ArcheryObstacle(id: obstacles.count, x: 0.5 - width / 2, y: y,
                                             width: width, height: height, kind: kind,
                                             motion: safeMotion))
        }

        mutating func addPair(x: Double, kind: ArcheryObstacleKind, width: Double,
                              height: Double, y: Double, motion: ArcheryObstacleMotion?) {
            let left = ArcheryObstacle(id: obstacles.count, x: x, y: y,
                                       width: width, height: height, kind: kind, motion: motion)
            let right = ArcheryObstacle(id: obstacles.count + 1, x: 1 - x - width, y: y,
                                        width: width, height: height, kind: kind,
                                        motion: motion?.mirrored())
            obstacles.append(left)
            obstacles.append(right)
        }
    }

    private static func build(pattern: ArcheryLayoutPattern, builder: inout Builder,
                              heightRange: ClosedRange<Double>,
                              widthRange: ClosedRange<Double>,
                              intensity: Double, groundMotionChance: Double,
                              allowHanging: Bool, allowFloating: Bool,
                              rng: inout ArcheryRandom) {
        func w() -> Double { Double.random(in: widthRange, using: &rng) }
        func groundH(_ range: ClosedRange<Double>? = nil) -> Double {
            Double.random(in: range ?? heightRange, using: &rng)
        }
        func groundY(_ h: Double) -> Double { ArcheryArena.groundY - h }
        /// 有效弹道带：越靠中线，可行弹道能抬得越高；越靠两侧，弹道越低。
        /// 按障碍 x 位置与自身高度给出真正能挡箭的高度，杜绝飘在弹道够不到的死区
        func effectiveBand(x: Double) -> (lo: Double, hi: Double) {
            let dx = abs(x - 0.5)
            let top = max(0.46, 0.46 + 7.0 * dx * dx)
            let bot = min(1.18, 1.00 + 0.5 * dx)
            return (top, bot)
        }
        func effFloatY(x: Double, height h: Double) -> Double {
            let band = effectiveBand(x: x)
            let lo = max(band.lo + 0.02, 0.58)
            let hi = min(band.hi - h - 0.02, 1.16 - h)
            guard hi > lo else { return max(0.72, min(1.10, band.hi - h - 0.02)) }
            return Double.random(in: lo...hi, using: &rng)
        }
        func effHangY(x: Double, height h: Double) -> Double {
            let band = effectiveBand(x: x)
            let lo = max(band.lo, 0.55)
            let hi = min(band.hi - h, 1.14 - h)
            guard hi > lo else { return max(0.68, min(1.02, band.hi - h)) }
            return Double.random(in: lo...hi, using: &rng)
        }
        /// 低半空悬浮：箱底距地面 0.03~0.09，压在两人之间的低弹道带上，不再是空门
        func lowFloatY(_ h: Double) -> Double {
            ArcheryArena.groundY - Double.random(in: 0.03...0.09, using: &rng) - h
        }
        /// 低半空中央箱的小幅垂直往复（始终留在低弹道带内）
        func lowCenterMotion(y: Double, height: Double) -> ArcheryObstacleMotion? {
            guard Double.random(in: 0...1, using: &rng) < 0.6 else { return nil }
            var amp = Double.random(in: 0.010...0.025, using: &rng) * intensity
            amp = min(amp, y - 0.03, ArcheryArena.groundY - 0.02 - y - height)
            guard amp >= 0.010 else { return nil }
            let period = max(1.8, Double.random(in: 2.8...4.8, using: &rng) / max(0.5, intensity))
            let phase = Double.random(in: 0...(2 * Double.pi), using: &rng)
            return ArcheryObstacleMotion(axis: .vertical, amplitude: amp, period: period, phase: phase)
        }
        func xIn(_ range: ClosedRange<Double>, _ width: Double) -> Double {
            let upper = max(range.lowerBound, range.upperBound - width)
            return Double.random(in: range.lowerBound...upper, using: &rng)
        }
        func motion(axis: ArcheryObstacleMotion.Axis, for kind: ArcheryObstacleKind,
                    x: Double, width: Double, y: Double, height: Double) -> ArcheryObstacleMotion? {
            let chance: Double
            switch kind {
            case .ground: chance = groundMotionChance
            case .hanging, .floating: chance = 1.0
            }
            guard Double.random(in: 0...1, using: &rng) < chance else { return nil }
            var amp = Double.random(in: (axis == .horizontal ? 0.025 : 0.020)...
                                              (axis == .horizontal ? 0.060 : 0.055), using: &rng) * intensity
            // 裁剪振幅，保证运动全程不出界、不穿地、不压人物、不越中线
            if axis == .horizontal {
                amp = min(amp, x - 0.18, 0.49 - x - width)
            } else {
                amp = min(amp, y - 0.03, ArcheryArena.groundY - 0.02 - y - height)
            }
            guard amp >= 0.012 else { return nil }
            let period = max(1.8, Double.random(in: 2.6...4.6, using: &rng) / max(0.5, intensity))
            let phase = Double.random(in: 0...(2 * Double.pi), using: &rng)
            return ArcheryObstacleMotion(axis: axis, amplitude: amp, period: period, phase: phase)
        }
        func centerMotion(kind: ArcheryObstacleKind, y: Double, height: Double) -> ArcheryObstacleMotion? {
            let chance = kind == .ground ? groundMotionChance : 1.0
            guard Double.random(in: 0...1, using: &rng) < chance else { return nil }
            var amp = Double.random(in: 0.018...0.045, using: &rng) * intensity
            amp = min(amp, y - 0.03, ArcheryArena.groundY - 0.02 - y - height)
            guard amp >= 0.012 else { return nil }
            let period = max(1.8, Double.random(in: 2.8...4.8, using: &rng) / max(0.5, intensity))
            let phase = Double.random(in: 0...(2 * Double.pi), using: &rng)
            return ArcheryObstacleMotion(axis: .vertical, amplitude: amp, period: period, phase: phase)
        }

        switch pattern {
        case .centralFort:
            let cw = w(), ch = groundH(0.30...0.44), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let pw = w(), ph = groundH(0.14...0.22), px = xIn(0.19...0.30, pw), py = groundY(ph)
            builder.addPair(x: px, kind: .ground, width: pw, height: ph, y: py,
                            motion: motion(axis: .horizontal, for: .ground, x: px, width: pw, y: py, height: ph))

        case .skyGate:
            let cw = w(), ch = Double.random(in: 0.12...0.19, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let pw = w(), ph = groundH(0.18...0.30), px = xIn(0.20...0.31, pw), py = groundY(ph)
            builder.addPair(x: px, kind: .ground, width: pw, height: ph, y: py,
                            motion: motion(axis: .horizontal, for: .ground, x: px, width: pw, y: py, height: ph))

        case .twinPillarGate:
            let cw = w(), ch = groundH(0.28...0.42), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let pw = w(), ph = groundH(0.30...0.42), px = xIn(0.36...0.43, pw), py = groundY(ph)
            builder.addPair(x: px, kind: .ground, width: pw, height: ph, y: py,
                            motion: motion(axis: .horizontal, for: .ground, x: px, width: pw, y: py, height: ph))

        case .centralTower:
            let cw = w(), ch = groundH(0.38...0.50), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            if allowFloating {
                let pw = w(), ph = Double.random(in: 0.060...0.088, using: &rng)
                let px = xIn(0.20...0.32, pw), py = effFloatY(x: px, height: ph)
                builder.addPair(x: px, kind: .floating, width: pw, height: ph, y: py,
                                motion: motion(axis: .horizontal, for: .floating, x: px, width: pw, y: py, height: ph))
            }

        case .centralStack:
            let cw = w(), ch = groundH(0.16...0.26), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let fw = w() * 0.9, fh = Double.random(in: 0.060...0.085, using: &rng)
            let fy = cy - fh - Double.random(in: 0.06...0.12, using: &rng)
            builder.addCenter(kind: allowFloating ? .floating : .ground, width: fw, height: fh, y: fy,
                              motion: centerMotion(kind: .floating, y: fy, height: fh))

        case .ascendingSteps:
            let cw = w(), ch = groundH(0.12...0.18), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let iw = w(), ih = groundH(0.20...0.28), ix = xIn(0.35...0.42, iw), iy = groundY(ih)
            builder.addPair(x: ix, kind: .ground, width: iw, height: ih, y: iy,
                            motion: motion(axis: .horizontal, for: .ground, x: ix, width: iw, y: iy, height: ih))
            let ow = w(), oh = groundH(0.30...0.42), ox = xIn(0.19...0.25, ow), oy = groundY(oh)
            builder.addPair(x: ox, kind: .ground, width: ow, height: oh, y: oy,
                            motion: motion(axis: .horizontal, for: .ground, x: ox, width: ow, y: oy, height: oh))

        case .descendingSteps:
            let cw = w(), ch = groundH(0.32...0.44), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let iw = w(), ih = groundH(0.20...0.28), ix = xIn(0.35...0.42, iw), iy = groundY(ih)
            builder.addPair(x: ix, kind: .ground, width: iw, height: ih, y: iy,
                            motion: motion(axis: .horizontal, for: .ground, x: ix, width: iw, y: iy, height: ih))
            let ow = w(), oh = groundH(0.12...0.18), ox = xIn(0.19...0.25, ow), oy = groundY(oh)
            builder.addPair(x: ox, kind: .ground, width: ow, height: oh, y: oy,
                            motion: motion(axis: .horizontal, for: .ground, x: ox, width: ow, y: oy, height: oh))

        case .equalTwinPillars:
            let cw = w(), ch = Double.random(in: 0.060...0.085, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let pw = w(), ph = groundH(0.26...0.36), px = xIn(0.27...0.34, pw), py = groundY(ph)
            builder.addPair(x: px, kind: .ground, width: pw, height: ph, y: py,
                            motion: motion(axis: .horizontal, for: .ground, x: px, width: pw, y: py, height: ph))

        case .threeTierStagger:
            let cw = w(), ch = groundH(0.20...0.30), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let iw = w(), ih = Double.random(in: 0.060...0.085, using: &rng)
            let ix = xIn(0.34...0.42, iw), iy = effFloatY(x: ix, height: ih)
            builder.addPair(x: ix, kind: .floating, width: iw, height: ih, y: iy,
                            motion: motion(axis: .vertical, for: .floating, x: ix, width: iw, y: iy, height: ih))
            if allowHanging {
                let ow = w(), oh = Double.random(in: 0.12...0.18, using: &rng)
                let ox = xIn(0.19...0.26, ow), oy = effHangY(x: ox, height: oh)
                builder.addPair(x: ox, kind: .hanging, width: ow, height: oh, y: oy,
                                motion: motion(axis: .horizontal, for: .hanging, x: ox, width: ow, y: oy, height: oh))
            }

        case .floatingArray:
            let cw = w(), ch = Double.random(in: 0.060...0.088, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let iw = w(), ih = Double.random(in: 0.060...0.088, using: &rng)
            let ix = xIn(0.34...0.42, iw), iy = effFloatY(x: ix, height: ih)
            builder.addPair(x: ix, kind: .floating, width: iw, height: ih, y: iy,
                            motion: motion(axis: .vertical, for: .floating, x: ix, width: iw, y: iy, height: ih))
            let ow = w(), oh = Double.random(in: 0.060...0.088, using: &rng)
            let ox = xIn(0.19...0.27, ow), oy = effFloatY(x: ox, height: oh)
            builder.addPair(x: ox, kind: .floating, width: ow, height: oh, y: oy,
                            motion: motion(axis: .horizontal, for: .floating, x: ox, width: ow, y: oy, height: oh))

        case .hangingForest:
            let cw = w(), ch = groundH(0.20...0.30), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            if allowHanging {
                let iw = w(), ih = Double.random(in: 0.12...0.18, using: &rng)
                let ix = xIn(0.34...0.42, iw), iy = effHangY(x: ix, height: ih)
                builder.addPair(x: ix, kind: .hanging, width: iw, height: ih, y: iy,
                                motion: motion(axis: .horizontal, for: .hanging, x: ix, width: iw, y: iy, height: ih))
                let ow = w(), oh = Double.random(in: 0.14...0.20, using: &rng)
                let ox = xIn(0.19...0.26, ow), oy = effHangY(x: ox, height: oh)
                builder.addPair(x: ox, kind: .hanging, width: ow, height: oh, y: oy,
                                motion: motion(axis: .horizontal, for: .hanging, x: ox, width: ow, y: oy, height: oh))
            }

        case .floatingLine:
            let cw = w(), ch = Double.random(in: 0.060...0.085, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let pw = w(), ph = ch, px = xIn(0.24...0.36, pw)
            builder.addPair(x: px, kind: .floating, width: pw, height: ph, y: cy,
                            motion: motion(axis: .vertical, for: .floating, x: px, width: pw, y: cy, height: ph))

        case .upperLowerClamp:
            let cw = w(), ch = Double.random(in: 0.060...0.085, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let pw = w(), ph = groundH(0.16...0.24), px = xIn(0.28...0.36, pw), py = groundY(ph)
            builder.addPair(x: px, kind: .ground, width: pw, height: ph, y: py,
                            motion: motion(axis: .horizontal, for: .ground, x: px, width: pw, y: py, height: ph))
            if allowHanging {
                let hw = pw, hh = Double.random(in: 0.12...0.18, using: &rng)
                let hy = effHangY(x: px, height: hh)
                builder.addPair(x: px, kind: .hanging, width: hw, height: hh, y: hy,
                                motion: nil)  // 与地面箱同 x，保持水平静止以免错开夹击
            }

        case .threeLayerStage:
            let cw = w(), ch = groundH(0.26...0.38), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let fw = w(), fh = Double.random(in: 0.060...0.085, using: &rng)
            let fx = xIn(0.32...0.40, fw), fy = effFloatY(x: fx, height: fh)
            builder.addPair(x: fx, kind: .floating, width: fw, height: fh, y: fy,
                            motion: motion(axis: .vertical, for: .floating, x: fx, width: fw, y: fy, height: fh))
            if allowHanging {
                let hw = w(), hh = Double.random(in: 0.12...0.18, using: &rng)
                let hx = xIn(0.19...0.26, hw), hy = effHangY(x: hx, height: hh)
                builder.addPair(x: hx, kind: .hanging, width: hw, height: hh, y: hy,
                                motion: motion(axis: .horizontal, for: .hanging, x: hx, width: hw, y: hy, height: hh))
            }

        case .crossFire:
            let cw = w(), ch = Double.random(in: 0.12...0.18, using: &rng), cy = lowFloatY(ch)
            builder.addCenter(kind: .floating, width: cw, height: ch, y: cy,
                              motion: lowCenterMotion(y: cy, height: ch))
            let iw = w(), ih = Double.random(in: 0.060...0.085, using: &rng), iy = Double.random(in: 0.46...0.62, using: &rng)
            let ix = xIn(0.34...0.42, iw)
            builder.addPair(x: ix, kind: .floating, width: iw, height: ih, y: iy,
                            motion: motion(axis: .vertical, for: .floating, x: ix, width: iw, y: iy, height: ih))
            let ow = w(), oh = groundH(0.28...0.40), ox = xIn(0.19...0.25, ow), oy = groundY(oh)
            builder.addPair(x: ox, kind: .ground, width: ow, height: oh, y: oy,
                            motion: motion(axis: .horizontal, for: .ground, x: ox, width: ow, y: oy, height: oh))

        case .slantedCorridor:
            let cw = w(), ch = groundH(0.12...0.18), cy = groundY(ch)
            builder.addCenter(kind: .ground, width: cw, height: ch, y: cy,
                              motion: centerMotion(kind: .ground, y: cy, height: ch))
            let iw = w(), ih = groundH(0.20...0.28), ix = xIn(0.34...0.42, iw), iy = groundY(ih)
            builder.addPair(x: ix, kind: .ground, width: iw, height: ih, y: iy,
                            motion: motion(axis: .horizontal, for: .ground, x: ix, width: iw, y: iy, height: ih))
            if allowHanging {
                let ow = w(), oh = Double.random(in: 0.12...0.18, using: &rng)
                let ox = xIn(0.19...0.26, ow), oy = effHangY(x: ox, height: oh)
                builder.addPair(x: ox, kind: .hanging, width: ow, height: oh, y: oy,
                                motion: motion(axis: .horizontal, for: .hanging, x: ox, width: ow, y: oy, height: oh))
            }
        }
    }
}

/// 连续 50 局布局指纹去重 + 模板轮转：内存环形缓存，跨单机/蓝牙、跨场次共用（重启 App 后重新计数）
final class ArcheryObstacleSequence {
    static let shared = ArcheryObstacleSequence()
    private var fingerprints: [String] = []
    private var recentPatterns: [ArcheryLayoutPattern] = []
    private static let maxAttempts = 120
    private static let attemptsPerPattern = 8

    func next(seed: Int, round: Int, difficulty: ArcheryDifficulty?) -> [ArcheryObstacle] {
        nextWithPattern(seed: seed, round: round, difficulty: difficulty).obstacles
    }

    func nextWithPattern(seed: Int, round: Int, difficulty: ArcheryDifficulty?)
        -> (pattern: ArcheryLayoutPattern, obstacles: [ArcheryObstacle]) {
        let pool = ArcheryObstacleFactory.allowedPatterns(for: difficulty)
        // 模板轮转：优先尝试最近没用过的模板，避免连续/密集重复同一布局
        let ordered = orderedPatterns(from: pool)
        for pattern in ordered {
            for attempt in 0..<Self.attemptsPerPattern {
                let result = ArcheryObstacleFactory.generateWithPattern(
                    seed: seed, round: round, difficulty: difficulty,
                    attempt: attempt, preferredPattern: pattern)
                let fp = ArcheryObstacleFactory.fingerprint(pattern: result.pattern, result.obstacles)
                if !fingerprints.contains(fp) {
                    remember(fp)
                    rememberPattern(result.pattern, poolCount: pool.count)
                    return result
                }
            }
        }
        // 兜底：轮转用尽仍撞指纹，用首选模板再取一个不同 attempt
        let fallback = ArcheryObstacleFactory.generateWithPattern(
            seed: seed, round: round, difficulty: difficulty,
            attempt: 999, preferredPattern: ordered.first)
        remember(ArcheryObstacleFactory.fingerprint(pattern: fallback.pattern, fallback.obstacles))
        rememberPattern(fallback.pattern, poolCount: pool.count)
        return fallback
    }

    /// 未用过模板优先，其次随机打散；保证不连续重复且覆盖全部模板
    private func orderedPatterns(from pool: [ArcheryLayoutPattern]) -> [ArcheryLayoutPattern] {
        guard pool.count > 1 else { return pool }
        var rng = SystemRandomNumberGenerator()
        var unused = pool.filter { !recentPatterns.contains($0) }
        var used = pool.filter { recentPatterns.contains($0) }
        unused.shuffle(using: &rng)
        used.shuffle(using: &rng)
        return unused + used
    }

    private func rememberPattern(_ pattern: ArcheryLayoutPattern, poolCount: Int) {
        recentPatterns.append(pattern)
        let limit = max(1, min(poolCount - 1, 8))
        if recentPatterns.count > limit {
            recentPatterns.removeFirst(recentPatterns.count - limit)
        }
    }

    private func remember(_ fp: String) {
        fingerprints.append(fp)
        if fingerprints.count > ArcheryObstacleFactory.fingerprintHistoryLimit {
            fingerprints.removeFirst(fingerprints.count - ArcheryObstacleFactory.fingerprintHistoryLimit)
        }
    }

    func reset() {
        fingerprints.removeAll()
        recentPatterns.removeAll()
    }
}

/// 单人模式 AI：按难度计算能命中的弹道，再加入瞄准偏差
enum ArcheryAI {
    /// 不带偏差的可行命中弹道（用于测试与 AI 基础解算）
    static func solutionShot(shooter: ArcherySide, obstacles: [ArcheryObstacle],
                             seed: Int, launchTime: Double = 0) -> ArcheryShot? {
        var rng = ArcheryRandom(seed: seed)
        var hits: [(angle: Double, speed: Double)] = []

        var angle = 8.0
        while angle <= 76.0 {
            var speed = 1.45
            while speed <= 3.0 {
                let shot = ArcheryEngine.angledShot(side: shooter, angleDegrees: angle, speed: speed)
                if ArcheryEngine.isHit(shot, shooter: shooter, obstacles: obstacles, launchTime: launchTime) {
                    hits.append((angle, speed))
                }
                speed += 0.08
            }
            angle += 2.5
        }
        guard let pick = hits.randomElement(using: &rng) else { return nil }
        return ArcheryEngine.angledShot(side: shooter, angleDegrees: pick.angle, speed: pick.speed)
    }

    static func chooseShot(shooter: ArcherySide, obstacles: [ArcheryObstacle],
                           difficulty: ArcheryDifficulty, seed: Int,
                           launchTime: Double = 0) -> ArcheryShot {
        var rng = ArcheryRandom(seed: seed)

        // 低难度会按概率故意打偏（射向高处），拉出明显的强弱差距
        let missRoll = Double.random(in: 0...1, using: &rng)
        if missRoll < difficulty.aiMissChance {
            let missAngle = Double.random(in: 58...72, using: &rng)
            let missSpeed = Double.random(in: 2.4...2.95, using: &rng)
            return ArcheryEngine.angledShot(side: shooter, angleDegrees: missAngle, speed: missSpeed)
        }

        guard let base = solutionShot(shooter: shooter, obstacles: obstacles,
                                      seed: seed &+ 17, launchTime: launchTime) else {
            let fallbackAngle = Double.random(in: 28...40, using: &rng)
            return ArcheryEngine.angledShot(side: shooter, angleDegrees: fallbackAngle, speed: 1.8)
        }
        let baseAngle = atan2(-base.vy, abs(base.vx)) * 180.0 / Double.pi
        let noise = Double.random(in: -difficulty.aimNoiseDegrees...difficulty.aimNoiseDegrees,
                                  using: &rng)
        return ArcheryEngine.angledShot(side: shooter,
                                        angleDegrees: max(1.0, baseAngle + noise),
                                        speed: hypot(base.vx, base.vy))
    }
}
