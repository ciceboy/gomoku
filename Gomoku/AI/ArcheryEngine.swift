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

    static func simulate(shot: ArcheryShot, shooter: ArcherySide,
                         obstacles: [ArcheryObstacle],
                         maxTime: Double = maxFlightTime) -> ArcherySimulation {
        let start = ArcheryArena.spawnPoint(of: shooter)
        let target = ArcheryArena.bodyRect(of: shooter.opposite)
        let maxSteps = max(1, Int(maxTime / dt))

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
            // 撞到障碍
            if obstacles.contains(where: { $0.rect.contains(p) }) {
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
    static func isHit(_ shot: ArcheryShot, shooter: ArcherySide, obstacles: [ArcheryObstacle]) -> Bool {
        if case .hitTarget = simulate(shot: shot, shooter: shooter, obstacles: obstacles).outcome {
            return true
        }
        return false
    }
}

/// 随机障碍生成：地面木箱、顶部吊箱、半空悬浮小箱；左右镜像对称保证双方公平，且保证左右都存在可命中的弹道
enum ArcheryObstacleFactory {
    static func generate(seed: Int, round: Int, difficulty: ArcheryDifficulty?) -> [ArcheryObstacle] {
        var rng = ArcheryRandom(seed: seed &+ round &* 7919)
        let countRange = difficulty?.obstacleCount ?? (2...4)
        let widthRange = difficulty?.obstacleWidthRange ?? (0.050...0.080)
        let heightRange = difficulty?.groundHeightRange ?? (0.20...0.42)
        let hangingChance = difficulty?.hangingChance ?? 0.28
        let floatingChance = difficulty?.floatingChance ?? 0.42

        for _ in 0..<60 {
            let count = Int.random(in: countRange, using: &rng)
            let pairCount = count / 2
            let hasCenter = count % 2 == 1
            let allowNonGround = count > 1
            var list: [ArcheryObstacle] = []
            var nextID = 0

            // 奇数个时先放一个居中箱（中线 x = 0.5），对双方完全对称
            if hasCenter {
                let w = Double.random(in: widthRange, using: &rng)
                let center = makeObstacle(id: nextID, x: 0.5 - w / 2, width: w,
                                          heightRange: heightRange,
                                          hangingChance: hangingChance, floatingChance: floatingChance,
                                          allowNonGround: allowNonGround, rng: &rng)
                list.append(center)
                nextID += 1
            }

            // 其余成对：左侧随机定位，右侧按中线镜像复制（类型、尺寸、高度完全一致）
            for i in 0..<pairCount {
                let w = Double.random(in: widthRange, using: &rng)
                let x: Double
                if pairCount == 1 {
                    // 单对：左半区随机，右缘给中线箱留出空间
                    let upper = (hasCenter ? 0.42 : 0.44) - w
                    x = Double.random(in: 0.20...max(0.20, upper), using: &rng)
                } else if i == 0 {
                    // 两对：第一对靠外侧，右缘不超过 0.33
                    x = Double.random(in: 0.20...0.24, using: &rng)
                } else {
                    // 第二对靠中间，左缘从 0.35 起，右缘不超过 0.47
                    x = Double.random(in: 0.35...max(0.35, 0.47 - w), using: &rng)
                }
                let left = makeObstacle(id: nextID, x: x, width: w,
                                        heightRange: heightRange,
                                        hangingChance: hangingChance, floatingChance: floatingChance,
                                        allowNonGround: allowNonGround, rng: &rng)
                let right = ArcheryObstacle(id: nextID + 1, x: 1 - x - w, y: left.y,
                                            width: w, height: left.height, kind: left.kind)
                list.append(left)
                list.append(right)
                nextID += 2
            }

            if isPlayable(list) {
                return list
            }
        }

        // 极端兜底：中间一个矮木箱（本身左右对称），保证两侧都能越过命中
        return [ArcheryObstacle(id: 0, x: 0.46, y: ArcheryArena.groundY - 0.30,
                                width: 0.08, height: 0.30, kind: .ground)]
    }

    /// 生成单个障碍的高度与类型（x、宽度由调用方决定，便于镜像复制）
    private static func makeObstacle(id: Int, x: Double, width: Double,
                                     heightRange: ClosedRange<Double>,
                                     hangingChance: Double, floatingChance: Double,
                                     allowNonGround: Bool, rng: inout ArcheryRandom) -> ArcheryObstacle {
        let roll = Double.random(in: 0...1, using: &rng)
        let hanging = allowNonGround && roll < hangingChance
        let floating = allowNonGround && !hanging && roll < hangingChance + floatingChance
        let y: Double
        let h: Double
        let kind: ArcheryObstacleKind
        if hanging {
            // 顶部吊箱：绳子从画面上沿吊下的小箱
            h = Double.random(in: 0.12...0.20, using: &rng)
            y = Double.random(in: 0.10...0.22, using: &rng)
            kind = .hanging
        } else if floating {
            // 半空悬浮小箱：不接绳、不落地
            h = Double.random(in: 0.060...0.090, using: &rng)
            y = Double.random(in: 0.34...0.60, using: &rng)
            kind = .floating
        } else {
            // 地面木箱
            h = Double.random(in: heightRange, using: &rng)
            y = ArcheryArena.groundY - h
            kind = .ground
        }
        return ArcheryObstacle(id: id, x: x, y: y, width: width, height: h, kind: kind)
    }

    static func isPlayable(_ obstacles: [ArcheryObstacle]) -> Bool {
        canHit(shooter: .host, obstacles: obstacles) && canHit(shooter: .guest, obstacles: obstacles)
    }

    private static func canHit(shooter: ArcherySide, obstacles: [ArcheryObstacle]) -> Bool {
        ArcheryAI.solutionShot(shooter: shooter, obstacles: obstacles, seed: 1) != nil
    }
}

/// 单人模式 AI：按难度计算能命中的弹道，再加入瞄准偏差
enum ArcheryAI {
    /// 不带偏差的可行命中弹道（用于测试与 AI 基础解算）
    static func solutionShot(shooter: ArcherySide, obstacles: [ArcheryObstacle],
                             seed: Int) -> ArcheryShot? {
        var rng = ArcheryRandom(seed: seed)
        var hits: [(angle: Double, speed: Double)] = []

        var angle = 8.0
        while angle <= 76.0 {
            var speed = 1.45
            while speed <= 3.0 {
                let shot = ArcheryEngine.angledShot(side: shooter, angleDegrees: angle, speed: speed)
                if ArcheryEngine.isHit(shot, shooter: shooter, obstacles: obstacles) {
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
                           difficulty: ArcheryDifficulty, seed: Int) -> ArcheryShot {
        var rng = ArcheryRandom(seed: seed)

        // 低难度会按概率故意打偏（射向高处），拉出明显的强弱差距
        let missRoll = Double.random(in: 0...1, using: &rng)
        if missRoll < difficulty.aiMissChance {
            let missAngle = Double.random(in: 58...72, using: &rng)
            let missSpeed = Double.random(in: 2.4...2.95, using: &rng)
            return ArcheryEngine.angledShot(side: shooter, angleDegrees: missAngle, speed: missSpeed)
        }

        guard let base = solutionShot(shooter: shooter, obstacles: obstacles, seed: seed &+ 17) else {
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
