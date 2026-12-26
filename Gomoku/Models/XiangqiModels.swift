import Foundation

/// 中国象棋阵营（红先黑后）
enum XiangqiSide: String, Codable, CaseIterable, Equatable {
    case red
    case black

    var opponent: XiangqiSide {
        switch self {
        case .red: return .black
        case .black: return .red
        }
    }

    var displayName: String {
        switch self {
        case .red: return "红方"
        case .black: return "黑方"
        }
    }

    /// 己方河界方向：红方从下往上（-1），黑方从上往下（+1）
    var forward: Int { self == .red ? -1 : 1 }

    /// 己方九宫行范围
    var palaceRows: ClosedRange<Int> { self == .red ? 7...9 : 0...2 }
}

/// 棋子种类
enum XiangqiPieceType: String, Codable, CaseIterable, Equatable {
    case general   // 帅 / 将
    case advisor   // 仕 / 士
    case elephant  // 相 / 象
    case horse     // 马
    case chariot   // 车
    case cannon    // 炮
    case soldier   // 兵 / 卒

    func name(for side: XiangqiSide) -> String {
        switch self {
        case .general:  return side == .red ? "帅" : "将"
        case .advisor:  return side == .red ? "仕" : "士"
        case .elephant: return side == .red ? "相" : "象"
        case .horse:    return "马"
        case .chariot:  return "车"
        case .cannon:   return "炮"
        case .soldier:  return side == .red ? "兵" : "卒"
        }
    }

    /// 子力基础价值
    var value: Int {
        switch self {
        case .general:  return 10_000
        case .chariot:  return 900
        case .cannon:   return 450
        case .horse:    return 400
        case .elephant: return 200
        case .advisor:  return 200
        case .soldier:  return 100
        }
    }
}

struct XiangqiPiece: Codable, Equatable {
    let type: XiangqiPieceType
    let side: XiangqiSide

    var name: String { type.name(for: side) }
}

struct XiangqiCoord: Hashable, Codable, Equatable {
    let row: Int
    let col: Int
}

/// 一步走法（含被吃棋子，便于同步与悔棋重建）
struct XiangqiMove: Codable, Equatable {
    let fromRow: Int
    let fromCol: Int
    let toRow: Int
    let toCol: Int
    let piece: XiangqiPiece
    let captured: XiangqiPiece?
}

/// 象棋对局结果
enum XiangqiResult: Equatable {
    case ongoing
    case win(XiangqiSide, reason: String)
    case draw
}

/// 象棋对局模式
enum XiangqiGameMode: Equatable {
    case singlePlayer(difficulty: AIDifficulty, humanSide: XiangqiSide)
    case bluetooth
}
