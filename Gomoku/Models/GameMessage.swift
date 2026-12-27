import Foundation

/// 蓝牙对战消息协议（Codable → JSON，经蓝牙 LE 传输）
enum GameMessage: Codable, Equatable {
    /// 落子
    case move(row: Int, col: Int, stone: Stone)
    /// 请求悔棋
    case undoRequest
    /// 同意悔棋（回退指定步数）
    case undoAccept(steps: Int)
    /// 拒绝（悔棋/重开），附原因
    case decline(String)
    /// 请求再来一局
    case restartRequest
    /// 同意再来一局
    case restartAccept
    /// 认输
    case resign(stone: Stone)
    /// 全量同步棋盘（连接建立 / 悔棋 / 重开后主机权威同步）
    case sync(moves: [Move], turn: Stone)
    /// 角色分配（主机通知客户端执子）
    case role(stone: Stone)
    /// 简单文本提示（如「对方请求悔棋」）
    case notice(String)
    /// 象棋走法
    case xiangqiMove(fromRow: Int, fromCol: Int, toRow: Int, toCol: Int)
    /// 象棋全量同步（连接建立 / 悔棋 / 重开后主机权威同步）
    case xiangqiSync(moves: [XiangqiMove], turn: XiangqiSide)
    /// 象棋角色分配（主机通知客户端执子）
    case xiangqiRole(side: XiangqiSide)
    /// 象棋认输
    case xiangqiResign(side: XiangqiSide)
    /// 五子棋 / 象棋：客机就绪，通知主机可以开局（主机收到后下发角色与棋盘）
    case ready
    /// 24 点：客机就绪，通知主机可以开始（主机收到后下发状态）
    case tfReady
    /// 24 点：主机权威状态广播
    case tfState(TwentyFourNetState)
    /// 24 点竞速：客机已完成题数
    case tfProgress(completed: Int)
    /// 24 点抢答：客机抢答
    case tfBuzz(question: Int)
    /// 24 点抢答：客机提交作答结果
    case tfAnswer(question: Int, correct: Bool)
    /// 24 点：客机请求再来一局
    case tfRematchRequest
    /// 弓箭：客机就绪，通知主机可以开始
    case archeryReady
    /// 弓箭：主机权威对局状态广播
    case archeryState(ArcheryMatchState)
    /// 弓箭：射箭出手（launchTime 为本局时钟发射时刻；主机→客机时带权威模拟结果，客机→主机时 simulation 为 nil）
    case archeryShot(round: Int, shooter: ArcherySide, vx: Double, vy: Double,
                     launchTime: Double, simulation: ArcherySimulation?)
    /// 弓箭：客机请求再来一局
    case archeryRematchRequest
    /// 21 点：客机就绪，通知主机可以开局
    case bjReady
    /// 21 点：主机权威对局状态广播
    case bjState(BlackjackMatchState)
    /// 21 点：操作指令（下注 / 要牌 / 停牌 / 下一局 / 重置本金）
    case bjAction(seat: BlackjackSeat, action: BlackjackAction)
    /// 21 点：客机请求再来一局
    case bjRematchRequest
    /// 你画我猜：客机就绪，通知主机可以开局
    case dgReady
    /// 你画我猜：主机权威状态广播
    case dgState(DrawGuessState)
    /// 你画我猜：笔画增量（同 id 分段合并）
    case dgStroke(DrawStroke)
    /// 你画我猜：清空画布
    case dgClear
    /// 你画我猜：撤销一笔
    case dgUndo
    /// 你画我猜：猜词提交
    case dgGuess(String)
    /// 你画我猜：画的人放弃本轮
    case dgSkip
    /// 你画我猜：进入下一轮
    case dgNext
    /// 你画我猜：客机请求再来一局
    case dgRematchRequest
    /// 你画我猜：主机每秒同步剩余时间
    case dgTick(secondsLeft: Int)
    /// 连接心跳（大厅等待与对局空闲时保活，不参与游戏逻辑）
    case ping
    /// 连接握手：告知对方本机显示名
    case hello(String)
    /// 主动离开对局/大厅
    case bye
}

/// 编解码工具
enum MessageCodec {
    static func encode(_ message: GameMessage) -> Data? {
        try? JSONEncoder().encode(message)
    }

    static func decode(_ data: Data) -> GameMessage? {
        try? JSONDecoder().decode(GameMessage.self, from: data)
    }
}

extension GameMessage {
    /// 连接日志里显示的消息名（不含关联值，便于合并统计）
    var logName: String {
        switch self {
        case .move: return "move"
        case .undoRequest: return "undoRequest"
        case .undoAccept: return "undoAccept"
        case .decline: return "decline"
        case .restartRequest: return "restartRequest"
        case .restartAccept: return "restartAccept"
        case .resign: return "resign"
        case .sync: return "sync"
        case .role: return "role"
        case .notice: return "notice"
        case .xiangqiMove: return "xiangqiMove"
        case .xiangqiSync: return "xiangqiSync"
        case .xiangqiRole: return "xiangqiRole"
        case .xiangqiResign: return "xiangqiResign"
        case .ready: return "ready"
        case .tfReady: return "tfReady"
        case .tfState: return "tfState"
        case .tfProgress: return "tfProgress"
        case .tfBuzz: return "tfBuzz"
        case .tfAnswer: return "tfAnswer"
        case .tfRematchRequest: return "tfRematchRequest"
        case .archeryReady: return "archeryReady"
        case .archeryState: return "archeryState"
        case .archeryShot: return "archeryShot"
        case .archeryRematchRequest: return "archeryRematchRequest"
        case .bjReady: return "bjReady"
        case .bjState: return "bjState"
        case .bjAction: return "bjAction"
        case .bjRematchRequest: return "bjRematchRequest"
        case .dgReady: return "dgReady"
        case .dgState: return "dgState"
        case .dgStroke: return "dgStroke"
        case .dgClear: return "dgClear"
        case .dgUndo: return "dgUndo"
        case .dgGuess: return "dgGuess"
        case .dgSkip: return "dgSkip"
        case .dgNext: return "dgNext"
        case .dgRematchRequest: return "dgRematchRequest"
        case .dgTick: return "dgTick"
        case .ping: return "ping"
        case .hello: return "hello"
        case .bye: return "bye"
        }
    }
}
