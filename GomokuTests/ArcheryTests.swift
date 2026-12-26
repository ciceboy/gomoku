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
        // 简单档只有一个地面木箱
        for seed in 1...20 {
            let obs = ArcheryObstacleFactory.generate(seed: seed * 17, round: 1, difficulty: .easy)
            XCTAssertEqual(obs.count, 1)
            XCTAssertEqual(obs.first?.kind, ArcheryObstacleKind.ground)
        }

        // 中高难度应出现悬浮小箱与吊箱，且各类障碍位置合法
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
                    XCTAssertGreaterThan(o.rect.minY, 0.3, "悬浮箱应在半空")
                    XCTAssertLessThan(o.rect.maxY, ArcheryArena.groundY - 0.3, "悬浮箱不落地")
                    XCTAssertLessThanOrEqual(o.rect.height, 0.095, "悬浮箱应是小箱子")
                }
                XCTAssertGreaterThanOrEqual(o.rect.x, 0.19)
                XCTAssertLessThanOrEqual(o.rect.x + o.rect.width, ArcheryArena.width)
            }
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
        let messages: [GameMessage] = [
            .archeryReady,
            .archeryState(state),
            .archeryShot(round: 4, shooter: .guest, vx: -1.5, vy: -0.8),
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
}
