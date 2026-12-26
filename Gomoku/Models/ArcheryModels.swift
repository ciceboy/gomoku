import Foundation

/// 弓箭对战的两方：主机在左（单人模式下为玩家），客机在右（单人模式下为 AI）
enum ArcherySide: String, Codable, Equatable {
    case host
    case guest

    var opposite: ArcherySide { self == .host ? .guest : .host }
}

/// 单人难度：障碍由简到繁，AI 瞄准误差由大到小
enum ArcheryDifficulty: String, Codable, CaseIterable, Identifiable {
    case easy
    case medium
    case hard
    case master
    case grandmaster

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .easy: return "简单"
        case .medium: return "中等"
        case .hard: return "困难"
        case .master: return "大师"
        case .grandmaster: return "无敌"
        }
    }

    var detail: String {
        switch self {
        case .easy: return "一层矮墙，AI 瞄准偏差较大"
        case .medium: return "两层障碍，AI 会算弹道但仍会打偏"
        case .hard: return "错位障碍，AI 命中率明显提高"
        case .master: return "多层窄缺口，AI 很少失手"
        case .grandmaster: return "复杂障碍，AI 几乎箭无虚发"
        }
    }

    var obstacleCount: ClosedRange<Int> {
        switch self {
        case .easy: return 1...1
        case .medium: return 2...2
        case .hard: return 2...3
        case .master: return 3...3
        case .grandmaster: return 3...4
        }
    }

    var groundHeightRange: ClosedRange<Double> {
        switch self {
        case .easy: return 0.22...0.42
        case .medium: return 0.28...0.58
        case .hard: return 0.34...0.72
        case .master: return 0.38...0.82
        case .grandmaster: return 0.42...0.88
        }
    }

    var obstacleWidthRange: ClosedRange<Double> {
        switch self {
        case .easy: return 0.065...0.085
        case .medium: return 0.060...0.080
        case .hard: return 0.055...0.075
        case .master: return 0.050...0.070
        case .grandmaster: return 0.045...0.062
        }
    }

    var hangingChance: Double {
        switch self {
        case .easy: return 0.0
        case .medium: return 0.22
        case .hard: return 0.32
        case .master: return 0.40
        case .grandmaster: return 0.48
        }
    }

    /// AI 瞄准角度的随机偏差（度）。人物缩小后命中角容差变小，噪声同步收窄
    var aimNoiseDegrees: Double {
        switch self {
        case .easy: return 7.0
        case .medium: return 3.2
        case .hard: return 2.4
        case .master: return 0.9
        case .grandmaster: return 0.15
        }
    }

    /// AI 故意打偏的概率（简单档明显更低）
    var aiMissChance: Double {
        switch self {
        case .easy: return 0.50
        case .medium: return 0.24
        case .hard: return 0.04
        case .master: return 0.0
        case .grandmaster: return 0.0
        }
    }
}

/// 弓箭对局模式
enum ArcheryGameMode: Equatable, Identifiable {
    case single(ArcheryDifficulty)
    case bluetooth

    var id: String {
        switch self {
        case .single(let d): return "single-\(d.rawValue)"
        case .bluetooth: return "bluetooth"
        }
    }
}

/// 障碍物矩形（场地逻辑坐标：宽 1.0、高 1.4，原点在左上角）
struct ArcheryRect: Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }

    func contains(_ p: ArcheryPoint) -> Bool {
        p.x >= x && p.x <= maxX && p.y >= y && p.y <= maxY
    }
}

struct ArcheryPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// 场地障碍物：ground 贴地，hanging 悬空
struct ArcheryObstacle: Codable, Equatable, Identifiable {
    let id: Int
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let isHanging: Bool

    var rect: ArcheryRect {
        ArcheryRect(x: x, y: y, width: width, height: height)
    }
}

/// 一次射击的初速度（场地方向单位/秒，y 轴向下为正）
struct ArcheryShot: Equatable {
    let vx: Double
    let vy: Double
}

enum ArcheryOutcome: Equatable {
    case hitTarget(ArcheryPoint)
    case hitObstacle(ArcheryPoint)
    case ground(ArcheryPoint)
    case outOfBounds
    case timeout
}

struct ArcherySimulation: Equatable {
    let path: [ArcheryPoint]
    let outcome: ArcheryOutcome
    let duration: TimeInterval
}

enum ArcheryPhase: String, Codable, Equatable {
    case aiming
    case roundOver
    case finished
}

/// 对局状态：蓝牙对局由主机权威维护并整包同步；单人模式本地维护
struct ArcheryMatchState: Codable, Equatable {
    /// 整场随机种子（决定每局障碍）
    var seed: Int
    /// 当前第几局（1 开始；蓝牙 10 局，5:5 时第 11 局加赛）
    var roundIndex: Int
    var phase: ArcheryPhase
    /// 当前轮到谁射箭
    var turn: ArcherySide
    var hostHP: Int
    var guestHP: Int
    var hostRoundsWon: Int
    var guestRoundsWon: Int
    var obstacles: [ArcheryObstacle]
    var winner: ArcherySide?
}

/// 比赛规则：3 点血、伤害、局分与加赛
enum ArcheryRules {
    static let startingHP = 3
    static let regularRounds = 10
    static let maxRounds = 11

    /// 把一次射击结果应用到对局状态（单人不计局分，血空即结束；蓝牙按局计分）
    static func applyingShot(to state: ArcheryMatchState, shooter: ArcherySide,
                             hit: Bool, isBluetooth: Bool) -> ArcheryMatchState {
        var s = state
        if hit {
            if shooter == .host {
                s.guestHP = max(0, s.guestHP - 1)
            } else {
                s.hostHP = max(0, s.hostHP - 1)
            }
        }

        if s.hostHP == 0 || s.guestHP == 0 {
            if !isBluetooth {
                s.phase = .finished
                s.winner = s.hostHP == 0 ? .guest : .host
                return s
            }
            if s.hostHP == 0 {
                s.guestRoundsWon += 1
            } else {
                s.hostRoundsWon += 1
            }
            if hasMatchWinner(s) {
                s.phase = .finished
                s.winner = s.hostRoundsWon > s.guestRoundsWon ? .host : .guest
            } else {
                s.phase = .roundOver
            }
        } else {
            s.turn = shooter.opposite
        }
        return s
    }

    /// 是否已经分出整场胜负：打满 10 局且局分不等，或第 11 局加赛结束
    static func hasMatchWinner(_ state: ArcheryMatchState) -> Bool {
        if state.roundIndex >= maxRounds { return true }
        if state.roundIndex >= regularRounds {
            return state.hostRoundsWon != state.guestRoundsWon
        }
        return false
    }

    /// 进入下一局：血量重置、刷新障碍、先后手交替
    static func nextRound(from state: ArcheryMatchState, obstacles: [ArcheryObstacle]) -> ArcheryMatchState {
        var s = state
        s.roundIndex += 1
        s.hostHP = startingHP
        s.guestHP = startingHP
        s.obstacles = obstacles
        s.phase = .aiming
        s.winner = nil
        s.turn = s.roundIndex % 2 == 1 ? .host : .guest
        return s
    }
}

/// 可复现的随机数生成器：同一 seed 生成同一组障碍（蓝牙双方一致）
struct ArcheryRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: Int) {
        var s = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15
        if s == 0 { s = 0x1234_5678_9ABC_DEF1 }
        state = s
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
