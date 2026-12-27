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
        case .easy: return "温和的缓慢移动障碍，AI 瞄准偏差较大"
        case .medium: return "移动木箱与悬浮箱，AI 会算弹道但仍会打偏"
        case .hard: return "移动木箱、吊箱与悬浮箱交错，AI 命中率明显提高"
        case .master: return "多种动态关卡挡路，AI 很少失手"
        case .grandmaster: return "复杂高速动态障碍，AI 几乎箭无虚发"
        }
    }

    var obstacleCount: ClosedRange<Int> {
        switch self {
        case .easy: return 1...3
        case .medium: return 3...3
        case .hard: return 3...3
        case .master: return 3...3
        case .grandmaster: return 3...5
        }
    }

    /// 允许的布局模板数量（16 种模板按难度逐步开放；蓝牙使用全部）
    var allowedPatternCount: Int {
        switch self {
        case .easy: return 5
        case .medium: return 7
        case .hard: return 11
        case .master: return 14
        case .grandmaster: return 16
        }
    }

    /// 障碍移动强度（速度/振幅系数）；简单档最慢，无敌档最快
    var motionIntensity: Double {
        switch self {
        case .easy: return 0.55
        case .medium: return 0.75
        case .hard: return 0.90
        case .master: return 1.05
        case .grandmaster: return 1.20
        }
    }

    /// 地面箱参与移动的概率（仅中高难度地面箱会滑动）
    var groundMotionChance: Double {
        switch self {
        case .easy, .medium: return 0.0
        case .hard: return 0.25
        case .master: return 0.40
        case .grandmaster: return 0.55
        }
    }

    /// 地面木箱高度范围
    var groundHeightRange: ClosedRange<Double> {
        switch self {
        case .easy: return 0.14...0.26
        case .medium: return 0.18...0.32
        case .hard: return 0.20...0.36
        case .master: return 0.22...0.40
        case .grandmaster: return 0.24...0.44
        }
    }

    var obstacleWidthRange: ClosedRange<Double> {
        switch self {
        case .easy: return 0.065...0.090
        case .medium: return 0.060...0.085
        case .hard: return 0.055...0.080
        case .master: return 0.050...0.075
        case .grandmaster: return 0.045...0.070
        }
    }

    /// 顶部吊箱出现概率
    var hangingChance: Double {
        switch self {
        case .easy: return 0.0
        case .medium: return 0.20
        case .hard: return 0.25
        case .master: return 0.30
        case .grandmaster: return 0.35
        }
    }

    /// 半空悬浮小箱出现概率
    var floatingChance: Double {
        switch self {
        case .easy: return 0.0
        case .medium: return 0.35
        case .hard: return 0.40
        case .master: return 0.45
        case .grandmaster: return 0.50
        }
    }

    /// AI 瞄准角度的随机偏差（度）。动态障碍与更多模板下重新校准，保持约 33%→97% 的命中梯度
    var aimNoiseDegrees: Double {
        switch self {
        case .easy: return 4.2
        case .medium: return 3.4
        case .hard: return 2.0
        case .master: return 1.2
        case .grandmaster: return 0.3
        }
    }

    /// AI 故意打偏的概率（简单档明显更高）
    var aiMissChance: Double {
        switch self {
        case .easy: return 0.18
        case .medium: return 0.16
        case .hard: return 0.12
        case .master: return 0.08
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

struct ArcheryPoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
}

/// 障碍类型：地面木箱、顶部吊箱、半空悬浮小箱
enum ArcheryObstacleKind: String, Codable, Equatable {
    case ground
    case hanging
    case floating
}

/// 障碍运动参数：位移是时间的确定性函数，主机与客机按同一时刻算出同一位置。
/// 负的 amplitude 表示方向反转，用于把左侧障碍的运动镜像到右侧。
struct ArcheryObstacleMotion: Codable, Equatable {
    enum Axis: String, Codable, Equatable {
        case horizontal
        case vertical
    }

    let axis: Axis
    let amplitude: Double
    let period: Double
    let phase: Double

    /// 在给定时刻相对基准位置的位移
    func offset(at time: Double) -> Double {
        guard period > 0 else { return 0 }
        return amplitude * sin(2.0 * Double.pi * time / period + phase)
    }

    /// 生成镜像运动：水平位移取反、垂直位移保持一致，保证任意时刻布局左右对称
    func mirrored() -> ArcheryObstacleMotion {
        ArcheryObstacleMotion(axis: axis,
                              amplitude: axis == .horizontal ? -amplitude : amplitude,
                              period: period,
                              phase: phase)
    }
}

/// 场地障碍物
struct ArcheryObstacle: Codable, Equatable, Identifiable {
    let id: Int
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let kind: ArcheryObstacleKind
    /// 运动参数；nil 表示静止障碍
    let motion: ArcheryObstacleMotion?

    /// 兼容旧构造（静止障碍）
    init(id: Int, x: Double, y: Double, width: Double, height: Double,
         kind: ArcheryObstacleKind, motion: ArcheryObstacleMotion? = nil) {
        self.id = id
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.kind = kind
        self.motion = motion
    }

    /// 基准时刻（t = 0）的矩形
    var rect: ArcheryRect {
        rect(at: 0)
    }

    /// 给定时刻的矩形
    func rect(at time: Double) -> ArcheryRect {
        guard let m = motion else {
            return ArcheryRect(x: x, y: y, width: width, height: height)
        }
        let off = m.offset(at: time)
        let px = m.axis == .horizontal ? x + off : x
        let py = m.axis == .vertical ? y + off : y
        return ArcheryRect(x: px, y: py, width: width, height: height)
    }
}

/// 一次射击的初速度（场地方向单位/秒，y 轴向下为正）
struct ArcheryShot: Equatable {
    let vx: Double
    let vy: Double
}

enum ArcheryOutcome: Codable, Equatable, Hashable {
    case hitTarget(ArcheryPoint)
    case hitObstacle(ArcheryPoint)
    case ground(ArcheryPoint)
    case outOfBounds
    case timeout
}

struct ArcherySimulation: Codable, Equatable {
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
