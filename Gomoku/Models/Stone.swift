import Foundation

/// 棋子颜色
enum Stone: String, Codable, CaseIterable, Equatable {
    case black
    case white

    var opponent: Stone {
        switch self {
        case .black: return .white
        case .white: return .black
        }
    }

    var displayName: String {
        switch self {
        case .black: return "黑棋"
        case .white: return "白棋"
        }
    }
}

/// 游戏模式
enum GameMode: Equatable {
    case singlePlayer(difficulty: AIDifficulty, humanStone: Stone)
    case bluetooth
}

/// AI 难度
enum AIDifficulty: String, CaseIterable, Identifiable, Equatable {
    case easy = "简单"
    case medium = "中等"
    case hard = "困难"
    case master = "大师"
    case grandmaster = "无敌"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .easy: return "休闲手感，落点随机，偶尔漏防"
        case .medium: return "完整棋型识别，攻防兼顾，会堵活三冲四"
        case .hard: return "两层推演 + 连续冲四连杀，主动造势"
        case .master: return "三层 α-β 搜索 + 攻防 VCF，兼顾双杀"
        case .grandmaster: return "四层深搜 + 连续冲四杀与拆杀，极难击败"
        }
    }
}

/// 对局结果
enum GameResult: Equatable {
    case ongoing
    case win(Stone, line: [BoardCoord])
    case draw
}

/// 棋盘坐标
struct BoardCoord: Hashable, Codable, Equatable {
    let row: Int
    let col: Int
}

/// 一步落子记录
struct Move: Codable, Equatable {
    let row: Int
    let col: Int
    let stone: Stone
}
