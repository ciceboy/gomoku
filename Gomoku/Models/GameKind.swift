import Foundation

/// 支持的游戏种类
enum GameKind: String, Codable, CaseIterable, Identifiable {
    case gomoku = "gomoku"
    case xiangqi = "xiangqi"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gomoku: return "五子棋"
        case .xiangqi: return "中国象棋"
        }
    }

    var subtitle: String {
        switch self {
        case .gomoku: return "15×15 休闲规则 · 连五即胜"
        case .xiangqi: return "楚河汉界 · 将死为胜"
        }
    }

    /// MultipeerConnectivity 服务类型（不同游戏互不可见，避免连错）
    var serviceType: String {
        switch self {
        case .gomoku: return "gomoku-bt"
        case .xiangqi: return "xiangqi-bt"
        }
    }

    var bonjourService: String { "_\(serviceType)._tcp" }
}
