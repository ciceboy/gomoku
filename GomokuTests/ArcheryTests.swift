import XCTest
@testable import Gomoku

final class ArcheryTests: XCTestCase {

    func testBasicBallisticsHitAndMiss() {
        let empty: [ArcheryObstacle] = []
        // 20°、2.0 初速：左右双方都能命中
        let hostShot = ArcheryEngine.angledShot(side: .host, angleDegrees: 20, speed: 2.0)
        if case .hitTarget = ArcheryEngine.simulate(shot: hostShot, shooter: .host, obstacles: empty).outcome {
            // 命中
        } else {
            XCTFail("左侧 20° 2.0 应命中")
        }
        let guestShot = ArcheryEngine.angledShot(side: .guest, angleDegrees: 20, speed: 2.0)
        if case .hitTarget = ArcheryEngine.simulate(shot: guestShot, shooter: .guest, obstacles: empty).outcome {
            // 命中
        } else {
            XCTFail("右侧 20° 2.0 应命中")
        }

        // 水平低射会落地
        let groundShot = ArcheryShot(vx: 0.8, vy: 0)
        if case .ground = ArcheryEngine.simulate(shot: groundShot, shooter: .host, obstacles: empty).outcome {
            // 落地
        } else {
            XCTFail("水平低射应落地")
        }
    }

    func testObstacleBlocksArrow() {
        let wall = ArcheryObstacle(id: 0, x: 0.45, y: 0.55, width: 0.10, height: 0.70, kind: .ground)
        let lowShot = ArcheryShot(vx: 2.0, vy: 0)
        if case .hitObstacle = ArcheryEngine.simulate(shot: lowShot, shooter: .host, obstacles: [wall]).outcome {
            // 撞墙
        } else {
            XCTFail("低平箭应被中间障碍挡住")
        }
    }

    func testDragShotDirectionAndPower() {
        // 向左拉（负 x、正 y 向下）→ 向右上飞
        guard let shot = ArcheryEngine.makeShot(dragX: -0.4, dragY: 0.2) else {
            XCTFail("应生成射击")
            return
        }
        XCTAssertGreaterThan(shot.vx, 0)
        XCTAssertLessThan(shot.vy, 0)
        XCTAssertLessThanOrEqual(hypot(shot.vx, shot.vy), 3.0001)
        XCTAssertNil(ArcheryEngine.makeShot(dragX: 0.001, dragY: 0.001), "拖动过短不发射")
    }

    func testDragPowerMapping() {
        // 拖动长度映射到 0~1 的力度，满力截断
        XCTAssertEqual(ArcheryEngine.dragPower(dragX: 0, dragY: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(ArcheryEngine.dragPower(dragX: -0.275, dragY: 0), 0.5, accuracy: 0.001)
        XCTAssertEqual(ArcheryEngine.dragPower(dragX: 0.8, dragY: 0.8), 1.0, accuracy: 0.0001)
    }

    func testArcherBodyIsSmallAndGrounded() {
        // 火柴人体型很小，脚底贴地，飞出点位于身体高度范围内
        for side in [ArcherySide.host, .guest] {
            let b = ArcheryArena.bodyRect(of: side)
            XCTAssertLessThanOrEqual(b.width, 0.055, "人物宽度应再缩小")
            XCTAssertLessThanOrEqual(b.height, 0.20, "人物高度应再缩小")
            XCTAssertEqual(b.maxY, ArcheryArena.groundY, accuracy: 0.001, "脚底应贴地")
            XCTAssertGreaterThanOrEqual(b.x, 0)
            XCTAssertLessThanOrEqual(b.maxX, ArcheryArena.width)
            let spawn = ArcheryArena.spawnPoint(of: side)
            XCTAssertGreaterThanOrEqual(spawn.y, b.y)
            XCTAssertLessThanOrEqual(spawn.y, b.maxY)
        }
    }

    func testObstacleKindsVaryAndRespectRules() {
        // 简单档障碍数量少、不含吊箱、中线必有障碍
        for seed in 1...20 {
            let obs = ArcheryObstacleFactory.generate(seed: seed * 17, round: 1, difficulty: .easy)
            XCTAssertTrue(ArcheryDifficulty.easy.obstacleCount.contains(obs.count))
            XCTAssertFalse(obs.contains { $0.kind == .hanging }, "简单档不出现吊箱")
            XCTAssertTrue(ArcheryObstacleFactory.coversCenterAtAllTimes(obs))
        }

        // 中高难度应出现悬浮小箱与吊箱，且各类障碍位置合法（任意时刻）
        var sawFloating = false
        var sawHanging = false
        for seed in 1...30 {
            let obs = ArcheryObstacleFactory.generate(seed: seed * 31, round: 1, difficulty: .grandmaster)
            for o in obs {
                switch o.kind {
                case .ground:
                    XCTAssertEqual(o.rect.maxY, ArcheryArena.groundY, accuracy: 0.001, "地面木箱应贴地")
                case .hanging:
                    sawHanging = true
                    XCTAssertLessThan(o.rect.maxY, 0.6, "吊箱应悬在顶部区域")
                case .floating:
                    sawFloating = true
                    XCTAssertGreaterThan(o.y, 0.3, "悬浮箱应在半空")
                    XCTAssertLessThan(o.y + o.height, ArcheryArena.groundY - 0.3, "悬浮箱不落地")
                    XCTAssertLessThanOrEqual(o.height, 0.095, "悬浮箱应是小箱子")
                }
                XCTAssertGreaterThanOrEqual(o.rect.x, 0.16)
                XCTAssertLessThanOrEqual(o.rect.x + o.rect.width, ArcheryArena.width)
            }
            XCTAssertTrue(ArcheryObstacleFactory.inBoundsAtAllTimes(obs), "运动全程不出界")
        }
        XCTAssertTrue(sawFloating, "高难度应出现半空悬浮小箱")
        XCTAssertTrue(sawHanging, "高难度应出现顶部吊箱")
    }

    func testObstacleGenerationDeterministicAndPlayable() {
        for difficulty in ArcheryDifficulty.allCases {
            let a = ArcheryObstacleFactory.generate(seed: 20261226, round: 1, difficulty: difficulty)
            let b = ArcheryObstacleFactory.generate(seed: 20261226, round: 1, difficulty: difficulty)
            XCTAssertEqual(a, b, "同一种子应生成相同障碍")
            XCTAssertTrue(difficulty.obstacleCount.contains(a.count), "障碍数量应匹配难度")
            for o in a {
                XCTAssertGreaterThanOrEqual(o.x, 0)
                XCTAssertLessThanOrEqual(o.x + o.width, ArcheryArena.width)
                XCTAssertGreaterThanOrEqual(o.y, 0)
                XCTAssertLessThanOrEqual(o.y + o.height, ArcheryArena.groundY + 0.001)
            }
            XCTAssertTrue(ArcheryObstacleFactory.isPlayable(a), "\(difficulty.rawValue) 障碍应保证双方可命中")
        }

        // 蓝牙随机障碍：多组种子与局数均需可玩
        for seed in 1...8 {
            for round in 1...10 {
                let obs = ArcheryObstacleFactory.generate(seed: seed, round: round, difficulty: nil)
                XCTAssertTrue(ArcheryObstacleFactory.isPlayable(obs), "seed \(seed) round \(round) 应可玩")
            }
        }
    }

    func testObstaclesAreMirrorSymmetricForBothSides() {
        // 每个障碍要么居中，要么在另一侧有完全一致的镜像伙伴；双方可命中格点数一致
        var samples: [(ArcheryDifficulty?, Int)] = []
        for difficulty in ArcheryDifficulty.allCases {
            samples.append((difficulty, 20261226))
        }
        samples.append((nil, 7))
        samples.append((nil, 21))
        for (diff, seed) in samples {
            let obs = ArcheryObstacleFactory.generate(seed: seed, round: 3, difficulty: diff)
            XCTAssertFalse(obs.isEmpty)
            XCTAssertTrue(ArcheryObstacleFactory.mirrorsAtAllTimes(obs), "运动全程左右镜像对称")
            XCTAssertTrue(ArcheryObstacleFactory.coversCenterAtAllTimes(obs), "运动全程中线有障碍")
            let hostHits = countHits(side: .host, obstacles: obs)
            let guestHits = countHits(side: .guest, obstacles: obs)
            XCTAssertGreaterThan(hostHits, 0, "应存在命中解")
            XCTAssertLessThanOrEqual(abs(hostHits - guestHits), 1, "双方命中解数量应基本一致")
        }
    }

    private func countHits(side: ArcherySide, obstacles: [ArcheryObstacle]) -> Int {
        var count = 0
        var angle = 8.0
        while angle <= 76.0 {
            var speed = 1.45
            while speed <= 3.0 {
                let shot = ArcheryEngine.angledShot(side: side, angleDegrees: angle, speed: speed)
                if ArcheryEngine.isHit(shot, shooter: side, obstacles: obstacles) { count += 1 }
                speed += 0.08
            }
            angle += 2.5
        }
        return count
    }

    func testFirstShooterAlternatesEveryRound() {
        // 第 1 局主机（左侧）先射，之后每局轮换，第 11 局加赛延续轮换
        var s = ArcheryMatchState(seed: 3, roundIndex: 1, phase: .aiming, turn: .host,
                                  hostHP: 3, guestHP: 3, hostRoundsWon: 0, guestRoundsWon: 0,
                                  obstacles: [], winner: nil)
        XCTAssertEqual(s.turn, .host, "第 1 局主机先射")
        for _ in 1...10 {
            s = ArcheryRules.nextRound(from: s, obstacles: [])
            let expected: ArcherySide = s.roundIndex % 2 == 1 ? .host : .guest
            XCTAssertEqual(s.turn, expected, "第 \(s.roundIndex) 局先射方应轮换")
        }
        XCTAssertEqual(s.roundIndex, 11)
        XCTAssertEqual(s.turn, .host, "第 11 局加赛延续轮换")
    }

    func testAISolutionAlwaysHits() {
        for difficulty in [ArcheryDifficulty.easy, .hard, .grandmaster] {
            let obs = ArcheryObstacleFactory.generate(seed: 12345, round: 2, difficulty: difficulty)
            for side in [ArcherySide.host, .guest] {
                guard let shot = ArcheryAI.solutionShot(shooter: side, obstacles: obs, seed: 7) else {
                    XCTFail("\(difficulty.rawValue) \(side.rawValue) 应存在命中解")
                    continue
                }
                if case .hitTarget = ArcheryEngine.simulate(shot: shot, shooter: side, obstacles: obs).outcome {
                    // 命中
                } else {
                    XCTFail("\(difficulty.rawValue) \(side.rawValue) AI 解应命中")
                }
            }
        }
    }

    func testSingleThreeHitRule() {
        var s = ArcheryMatchState(seed: 1, roundIndex: 1, phase: .aiming, turn: .host,
                                  hostHP: 3, guestHP: 3, hostRoundsWon: 0, guestRoundsWon: 0,
                                  obstacles: [], winner: nil)
        for expected in [2, 1] {
            s = ArcheryRules.applyingShot(to: s, shooter: .host, hit: true, isBluetooth: false)
            XCTAssertEqual(s.guestHP, expected)
            XCTAssertEqual(s.phase, .aiming)
        }
        s = ArcheryRules.applyingShot(to: s, shooter: .host, hit: true, isBluetooth: false)
        XCTAssertEqual(s.guestHP, 0)
        XCTAssertEqual(s.phase, .finished)
        XCTAssertEqual(s.winner, .host)
    }

    func testBluetoothTenRoundsAndFiveFiveExtraRound() {
        var s = ArcheryMatchState(seed: 9, roundIndex: 1, phase: .aiming, turn: .host,
                                  hostHP: 3, guestHP: 3, hostRoundsWon: 0, guestRoundsWon: 0,
                                  obstacles: [], winner: nil)
        for round in 1...10 {
            // 主队赢奇数局、客队赢偶数局，形成 5:5
            let hostWins = round % 2 == 1
            s.hostHP = hostWins ? 3 : 1
            s.guestHP = hostWins ? 1 : 3
            s.phase = .aiming
            s.winner = nil
            s = ArcheryRules.applyingShot(to: s, shooter: hostWins ? .host : .guest,
                                          hit: true, isBluetooth: true)
            XCTAssertEqual(s.phase, .roundOver, "第 \(round) 局结束应进入局间")
            XCTAssertEqual(s.hostRoundsWon + s.guestRoundsWon, round)
            if round < 10 {
                s = ArcheryRules.nextRound(from: s, obstacles: [])
            }
        }
        XCTAssertEqual(s.roundIndex, 10)
        XCTAssertEqual(s.hostRoundsWon, 5)
        XCTAssertEqual(s.guestRoundsWon, 5)
        XCTAssertFalse(ArcheryRules.hasMatchWinner(s), "5:5 尚未分出胜负")

        s = ArcheryRules.nextRound(from: s, obstacles: [])
        XCTAssertEqual(s.roundIndex, 11, "5:5 应进入第 11 局加赛")
        XCTAssertEqual(s.hostHP, 3)
        XCTAssertEqual(s.guestHP, 3)
        XCTAssertEqual(s.turn, .host)

        s.hostHP = 3
        s.guestHP = 1
        s = ArcheryRules.applyingShot(to: s, shooter: .host, hit: true, isBluetooth: true)
        XCTAssertEqual(s.phase, .finished)
        XCTAssertEqual(s.winner, .host)
        XCTAssertEqual(s.hostRoundsWon, 6)
        XCTAssertEqual(s.guestRoundsWon, 5)
    }

    func testDifficultyAIGraduallyHarder() {
        // 简单 → 无敌：瞄准噪声逐步减小、故意打偏概率不增、障碍逐步变高变复杂
        let all = ArcheryDifficulty.allCases
        XCTAssertEqual(all.map { $0.displayName }, ["简单", "中等", "困难", "大师", "无敌"])
        for i in 1..<all.count {
            XCTAssertLessThan(all[i].aimNoiseDegrees, all[i - 1].aimNoiseDegrees)
            XCTAssertLessThanOrEqual(all[i].aiMissChance, all[i - 1].aiMissChance)
            XCTAssertGreaterThanOrEqual(all[i].groundHeightRange.upperBound,
                                        all[i - 1].groundHeightRange.upperBound)
            XCTAssertGreaterThanOrEqual(all[i].hangingChance, all[i - 1].hangingChance)
            XCTAssertGreaterThanOrEqual(all[i].floatingChance, all[i - 1].floatingChance)
            XCTAssertGreaterThanOrEqual(all[i].obstacleCount.upperBound, all[i - 1].obstacleCount.upperBound)
        }
    }

    func testArcheryMessageCodec() {
        let obstacle = ArcheryObstacle(id: 0, x: 0.4, y: 0.8, width: 0.06, height: 0.5, kind: .ground)
        let state = ArcheryMatchState(seed: 77, roundIndex: 4, phase: .aiming, turn: .guest,
                                      hostHP: 2, guestHP: 3, hostRoundsWon: 2, guestRoundsWon: 1,
                                      obstacles: [obstacle], winner: nil)
        let sim = ArcherySimulation(path: [ArcheryPoint(x: 0.148, y: 1.21),
                                           ArcheryPoint(x: 0.90, y: 1.18)],
                                    outcome: .hitTarget(ArcheryPoint(x: 0.90, y: 1.18)),
                                    duration: 0.42)
        let messages: [GameMessage] = [
            .archeryReady,
            .archeryState(state),
            .archeryShot(round: 4, shooter: .guest, vx: -1.5, vy: -0.8,
                         launchTime: 1.25, simulation: sim),
            .archeryShot(round: 4, shooter: .guest, vx: -1.5, vy: -0.8,
                         launchTime: 1.25, simulation: nil),
            .archeryRematchRequest
        ]
        for m in messages {
            guard let data = MessageCodec.encode(m) else {
                XCTFail("编码失败: \(m)")
                continue
            }
            XCTAssertEqual(MessageCodec.decode(data), m)
        }
    }

    func testGameKindArchery() {
        XCTAssertEqual(GameKind.archery.serviceType, "archery-bt")
        XCTAssertEqual(GameKind.archery.bonjourService, "_archery-bt._tcp")
    }

    // MARK: - 动态障碍 / 模板 / 去重

    func testObstacleMotionDeterministicMirroredAndBounded() {
        let motion = ArcheryObstacleMotion(axis: .horizontal, amplitude: 0.04, period: 3.0, phase: 0.5)
        let mirrored = motion.mirrored()
        for t in stride(from: 0.0, through: 6.0, by: 0.25) {
            XCTAssertEqual(motion.offset(at: t), -mirrored.offset(at: t), accuracy: 1e-9,
                           "镜像障碍的水平位移应始终相反")
            XCTAssertEqual(motion.offset(at: t + motion.period), motion.offset(at: t), accuracy: 1e-9,
                           "运动应按周期重复")
        }
        let vertical = ArcheryObstacleMotion(axis: .vertical, amplitude: 0.03, period: 2.5, phase: 0.2)
        XCTAssertEqual(vertical.mirrored(), vertical, "垂直运动的镜像保持一致")
        let obs = ArcheryObstacle(id: 0, x: 0.4, y: 0.5, width: 0.06, height: 0.08,
                                  kind: .floating, motion: vertical)
        XCTAssertEqual(obs.rect(at: 0), obs.rect(at: vertical.period))
        XCTAssertNotEqual(obs.rect(at: 0), obs.rect(at: 0.6), "运动障碍的位置应随时间变化")
    }

    func testEveryRoundHasCenterObstacleAndIsPlayable() {
        for difficulty in ArcheryDifficulty.allCases {
            for round in 1...8 {
                let obs = ArcheryObstacleFactory.generate(seed: 20261226 &+ round,
                                                          round: round, difficulty: difficulty)
                XCTAssertFalse(obs.isEmpty)
                XCTAssertTrue(difficulty.obstacleCount.contains(obs.count), "数量应匹配难度")
                XCTAssertTrue(ArcheryObstacleFactory.coversCenterAtAllTimes(obs), "中线区域必有障碍")
                XCTAssertTrue(ArcheryObstacleFactory.mirrorsAtAllTimes(obs), "全程镜像对称")
                XCTAssertTrue(ArcheryObstacleFactory.inBoundsAtAllTimes(obs), "全程不出界")
                XCTAssertTrue(ArcheryObstacleFactory.isPlayable(obs), "全程双方可命中")
            }
        }
        for seed in 1...10 {
            for round in 1...10 {
                let obs = ArcheryObstacleFactory.generate(seed: seed, round: round, difficulty: nil)
                XCTAssertTrue(ArcheryObstacleFactory.coversCenterAtAllTimes(obs))
                XCTAssertTrue(ArcheryObstacleFactory.mirrorsAtAllTimes(obs))
                XCTAssertTrue(ArcheryObstacleFactory.isPlayable(obs))
            }
        }
    }

    func testLayoutPatternsCoverAtLeastTwelve() {
        var seen = Set<ArcheryLayoutPattern>()
        for seed in 1...120 {
            let result = ArcheryObstacleFactory.generateWithPattern(seed: seed * 37,
                                                                    round: 1, difficulty: nil)
            seen.insert(result.pattern)
        }
        XCTAssertGreaterThanOrEqual(seen.count, 12, "模板应足够丰富")
    }

    func testFiftyRoundsHaveUniqueFingerprints() {
        let seq = ArcheryObstacleSequence.shared
        seq.reset()
        var seen = Set<String>()
        for round in 1...ArcheryObstacleFactory.fingerprintHistoryLimit {
            let result = seq.nextWithPattern(seed: 777_777, round: round, difficulty: nil)
            let obs = result.obstacles
            let fp = ArcheryObstacleFactory.fingerprint(pattern: result.pattern, obs)
            XCTAssertFalse(seen.contains(fp), "第 \(round) 局布局不应与之前重复")
            seen.insert(fp)
            XCTAssertTrue(ArcheryObstacleFactory.coversCenterAtAllTimes(obs))
            XCTAssertTrue(ArcheryObstacleFactory.mirrorsAtAllTimes(obs))
        }
        XCTAssertEqual(seen.count, ArcheryObstacleFactory.fingerprintHistoryLimit)
        seq.reset()
    }

    func testMovingObstacleChangesHitOutcomeByLaunchTime() {
        // 中线悬浮箱水平往复：同一支箭在不同发射时刻结果不同，说明移动真实参与碰撞
        let motion = ArcheryObstacleMotion(axis: .horizontal, amplitude: 0.16, period: 2.0, phase: 0.0)
        let obs = [ArcheryObstacle(id: 0, x: 0.5 - 0.03, y: 1.00, width: 0.06, height: 0.08,
                                   kind: .floating, motion: motion)]
        let shot = ArcheryShot(vx: 2.0, vy: 0.0)
        let outcomes = Set(stride(from: 0.0, through: 2.0, by: 0.25).map { t in
            ArcheryEngine.simulate(shot: shot, shooter: .host, obstacles: obs, launchTime: t).outcome
        })
        XCTAssertGreaterThan(outcomes.count, 1, "运动障碍应让同一弹道在不同时刻产生不同结果")
    }

    func testPatternRotationAvoidsConsecutiveRepeats() {
        let seq = ArcheryObstacleSequence.shared
        seq.reset()
        // 单机简单档：连续开局应轮转全部温和模板，不出现连续相同模板
        var last: ArcheryLayoutPattern?
        var seen = Set<ArcheryLayoutPattern>()
        for round in 1...20 {
            let result = seq.nextWithPattern(seed: 123_456 &+ round, round: 1, difficulty: .easy)
            if let last = last {
                XCTAssertNotEqual(result.pattern, last, "第 \(round) 局不应与上一局同模板")
            }
            last = result.pattern
            seen.insert(result.pattern)
        }
        XCTAssertEqual(seen, Set(ArcheryLayoutPattern.gentlePatterns), "简单档应覆盖全部温和模板")
        // 蓝牙：整场 10 局同样不连续重复模板
        seq.reset()
        last = nil
        for round in 1...10 {
            let result = seq.nextWithPattern(seed: 424_242, round: round, difficulty: nil)
            if let last = last {
                XCTAssertNotEqual(result.pattern, last, "蓝牙第 \(round) 局不应与上一局同模板")
            }
            last = result.pattern
        }
        seq.reset()
    }

    func testCenterLowLaneAlwaysBlocked() {
        // 所有难度与蓝牙每局，中线低弹道带全程有障碍挡路，不出现两人之间下方空门
        for difficulty in ArcheryDifficulty.allCases {
            for round in 1...10 {
                let obs = ArcheryObstacleFactory.generate(seed: 90210 &+ round,
                                                          round: round, difficulty: difficulty)
                XCTAssertTrue(ArcheryObstacleFactory.coversCenterLowLaneAtAllTimes(obs),
                              "\(difficulty.displayName) 第 \(round) 局中线低弹道带应有障碍")
            }
        }
        for seed in 1...20 {
            for round in 1...6 {
                let obs = ArcheryObstacleFactory.generate(seed: seed, round: round, difficulty: nil)
                XCTAssertTrue(ArcheryObstacleFactory.coversCenterLowLaneAtAllTimes(obs))
                XCTAssertTrue(ArcheryObstacleFactory.isPlayable(obs))
            }
        }
    }

    func testEveryObstacleActuallyBlocksAnEffectiveShot() {
        // 每个障碍都必须至少能拦住一条无障碍时可命中对方的弹道，杜绝高处纯装饰摆设
        XCTAssertFalse(ArcheryEngine.effectivePaths.isEmpty)
        for difficulty in ArcheryDifficulty.allCases {
            for round in 1...8 {
                let obs = ArcheryObstacleFactory.generate(seed: 31337 &+ round,
                                                          round: round, difficulty: difficulty)
                XCTAssertTrue(ArcheryObstacleFactory.allObstaclesEffective(obs),
                              "\(difficulty.displayName) 第 \(round) 局存在挡不到任何箭的摆设障碍")
            }
        }
        for seed in 1...12 {
            for round in 1...5 {
                let obs = ArcheryObstacleFactory.generate(seed: seed, round: round, difficulty: nil)
                XCTAssertTrue(ArcheryObstacleFactory.allObstaclesEffective(obs),
                              "蓝牙 seed=\(seed) 第 \(round) 局存在挡不到任何箭的摆设障碍")
            }
        }
    }
}
