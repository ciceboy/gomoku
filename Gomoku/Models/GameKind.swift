import Foundation

/// 支持的游戏种类
enum GameKind: String, Codable, CaseIterable, Identifiable {
    case gomoku = "gomoku"
    case xiangqi = "xiangqi"
    case twentyFour = "twentyfour"
    case archery = "archery"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gomoku: return "五子棋"
        case .xiangqi: return "中国象棋"
        case .twentyFour: return "24点"
        case .archery: return "弓箭对决"
        }
    }

    var subtitle: String {
        switch self {
        case .gomoku: return "15×15 休闲规则 · 连五即胜"
        case .xiangqi: return "楚河汉界 · 将死为胜"
        case .twentyFour: return "四个数字凑 24 · 单人与蓝牙对战"
        case .archery: return "3 血对决 · 拖动拉弓射箭"
        }
    }

    /// MultipeerConnectivity 服务类型（不同游戏互不可见，避免连错）
    var serviceType: String {
        switch self {
        case .gomoku: return "gomoku-bt"
        case .xiangqi: return "xiangqi-bt"
        case .twentyFour: return "twentyfour-bt"
        case .archery: return "archery-bt"
        }
    }

    var bonjourService: String { "_\(serviceType)._tcp" }
}
