import Foundation

/// 21 点花色
enum BlackjackSuit: String, Codable, CaseIterable {
    case spades, hearts, clubs, diamonds

    var symbol: String {
        switch self {
        case .spades: return "♠"
        case .hearts: return "♥"
        case .clubs: return "♣"
        case .diamonds: return "♦"
        }
    }

    var isRed: Bool { self == .hearts || self == .diamonds }
}

/// 21 点单张牌：rank 1=A，2...10 为数字牌，11=J，12=Q，13=K
struct BlackjackCard: Codable, Equatable, Identifiable {
    let rank: Int
    let suit: BlackjackSuit

    var id: String { "\(suit.rawValue)-\(rank)" }

    var label: String {
        switch rank {
        case 1: return "A"
        case 11: return "J"
        case 12: return "Q"
        case 13: return "K"
        default: return "\(rank)"
        }
    }
}

/// 对局中的两个席位（蓝牙：主机 / 客机；单机：主机=玩家，客机=AI 庄家）
enum BlackjackSeat: String, Codable, Equatable {
    case host, guest

    var opponent: BlackjackSeat { self == .host ? .guest : .host }
}

/// 21 点阶段
enum BlackjackPhase: String, Codable, Equatable {
    case betting      // 闲家选择下注额
    case playerTurn   // 闲家要牌 / 停牌
    case bankerTurn   // 庄家要牌 / 停牌（由坐庄方手动逐张操作）
    case settled      // 本局已结算，可进入下一局
}

/// 最近一次桌面动作提示（用于逐张展示要牌 / 停牌过程）
enum BlackjackTableAction: String, Codable, Equatable {
    case revealHole   // 庄家翻开暗牌，轮到庄家
    case bankerHit    // 庄家要牌
    case bankerStand  // 庄家停牌
    case playerHit    // 闲家要牌
    case playerStand  // 闲家停牌
}

/// 一局结算结果
struct BlackjackOutcome: Codable, Equatable {
    /// 赢家；nil 表示平局（退注）
    let winner: BlackjackSeat?
    /// 输家付给赢家的金额（非负，黑杰克为 1.5 倍下注）
    let amount: Int
    let playerTotal: Int
    let bankerTotal: Int
    let reason: String
}

/// 21 点主机权威对局状态（蓝牙随 bjState 下发；两端按同一份状态渲染）
struct BlackjackMatchState: Codable, Equatable {
    var roundIndex: Int
    var phase: BlackjackPhase
    /// 本局坐庄方（蓝牙每局轮换；单机固定 AI=guest 坐庄）
    var dealer: BlackjackSeat
    var stake: Int
    var hostChips: Int
    var guestChips: Int
    /// 闲家手牌
    var playerHand: [BlackjackCard]
    /// 庄家手牌
    var bankerHand: [BlackjackCard]
    var outcome: BlackjackOutcome?
    /// 庄家第二张是否作为暗牌隐藏（闲家行动阶段）
    var holeHidden: Bool
    /// 最近一次动作提示（逐张展示要牌 / 停牌）
    var lastAction: BlackjackTableAction?
    /// 是否单机模式
    var isSingle: Bool

    var playerSeat: BlackjackSeat { dealer.opponent }

    func hand(for seat: BlackjackSeat) -> [BlackjackCard] {
        seat == dealer ? bankerHand : playerHand
    }

    func chips(for seat: BlackjackSeat) -> Int {
        seat == .host ? hostChips : guestChips
    }

    /// 指定视角下某方手牌的可见程度（结算前互不完全亮牌）
    func handMask(for seat: BlackjackSeat, viewer: BlackjackSeat) -> BlackjackHandMask {
        guard phase != .settled, seat != viewer else { return .none }
        if viewer == dealer { return .allCards }   // 庄家看闲家：结算前全隐藏
        if holeHidden { return .holeCard }         // 闲家看庄家：藏第二张暗牌
        return .none
    }
}

/// 手牌可见程度（纯界面视角，不改变权威手牌数据）
enum BlackjackHandMask: Equatable {
    case none       // 全明
    case holeCard   // 第一张明牌，其余隐藏（庄家暗牌）
    case allCards   // 整手隐藏（结算前庄家看闲家）
}

/// 蓝牙 21 点操作指令
enum BlackjackAction: Codable, Equatable {
    case bet(Int)
    case hit
    case stand
    case nextRound
    case resetChips
}

/// 21 点游戏模式
enum BlackjackGameMode: Equatable, Identifiable {
    case single
    case bluetooth

    var id: String {
        switch self {
        case .single: return "single"
        case .bluetooth: return "bluetooth"
        }
    }
}
