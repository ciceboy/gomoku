import Foundation
import SwiftUI
import Combine

/// 对手发来的待确认请求
enum RequestKind: Equatable {
    case undo
    case restart
}

/// 对局状态机：协调棋盘、单机 AI 与蓝牙对战
final class GameViewModel: ObservableObject {
    @Published var board = Board()
    @Published var mode: GameMode
    @Published var myStone: Stone
    @Published var aiThinking = false
    @Published var pendingRequest: RequestKind?
    @Published var toast: String?
    @Published var showResult = false
    @Published var disconnected = false
    @Published var reconnecting = false

    private var aiWorkItem: DispatchWorkItem?
    private var toastWorkItem: DispatchWorkItem?
    private var readyTimer: Timer?
    private var matchStarted = false
    private let bt = BluetoothService.shared

    init(mode: GameMode) {
        self.mode = mode
        switch mode {
        case .singlePlayer(_, let humanStone):
            self.myStone = humanStone
        case .bluetooth:
            self.myStone = bt.isHost ? .black : .white
        }
        bindBluetooth()
        // 蓝牙：客机进入对局后周期性发送就绪，主机收到后再下发角色与棋盘。
        // 不再由主机在 init 里抢先发送，避免客机界面尚未绑定回调时开局消息丢失。
        if case .bluetooth = mode, !bt.isHost {
            startReadyLoop()
        }
        // 单机执白（后手）时，AI 执黑先手开局
        if case .singlePlayer = mode, myStone == .white {
            scheduleAI()
        }
    }

    deinit {
        aiWorkItem?.cancel()
        toastWorkItem?.cancel()
        readyTimer?.invalidate()
        // 蓝牙会话由界面退出时的 leaveToMenu 负责断开；这里不再主动断开，
        // 避免 SwiftUI 重绘产生的临时 ViewModel 被销毁时误切刚建立的连接。
    }

    // MARK: - 蓝牙消息绑定

    private func bindBluetooth() {
        guard case .bluetooth = mode else { return }
        bt.bind(owner: self,
                message: { [weak self] message in self?.handle(message) },
                connected: { [weak self] in
                    guard let self = self else { return }
                    self.disconnected = false
                    self.reconnecting = false
                    guard self.bt.isHost else { return }
                    // 断线重连成功：主机重新分配角色并同步断点，继续对局
                    self.myStone = .black
                    self.sendOpeningSync()
                },
                disconnected: { [weak self] in
                    self?.showToast("对手已断开连接")
                    self?.disconnected = true
                    self?.reconnecting = false
                },
                connectFailed: { [weak self] in
                    self?.reconnecting = false
                    self?.disconnected = true
                    self?.showToast("重连失败，请确认两台设备都已点「重新连接」")
                })
    }

    /// 客机就绪重发循环：直到收到角色/棋盘或离开对局
    private func startReadyLoop() {
        matchStarted = false
        readyTimer?.invalidate()
        if bt.isConnected { bt.send(.ready) }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] timer in
            guard let self = self, !self.matchStarted, !self.bt.isHost else {
                timer.invalidate()
                return
            }
            if self.bt.isConnected { self.bt.send(.ready) }
        }
        readyTimer = timer
    }

    private func markStarted() {
        matchStarted = true
        readyTimer?.invalidate()
        readyTimer = nil
    }

    private func sendOpeningSync() {
        bt.send(.role(stone: .black))
        bt.send(.sync(moves: board.moves, turn: board.currentTurn))
    }

    // MARK: - 断线重连

    func reconnect() {
        guard case .bluetooth = mode else { return }
        reconnecting = true
        disconnected = false
        if bt.isHost {
            bt.reconnectAsHost()
        } else {
            bt.reconnectAsGuest()
        }
    }

    func cancelReconnect() {
        bt.disconnect(source: "取消重连-五子棋")
        reconnecting = false
        disconnected = true
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .ready:
            // 客机就绪：主机下发角色与当前棋盘（开局 / 对局页晚进入均可幂等同步）
            guard bt.isHost else { return }
            matchStarted = true
            myStone = .black
            sendOpeningSync()

        case .move(let row, let col, let stone):
            var moves = board.moves
            if row >= 0, row < Board.size, col >= 0, col < Board.size {
                moves.append(Move(row: row, col: col, stone: stone))
                board = Board(moves: moves)
                checkResult()
            }

        case .sync(let moves, let turn):
            markStarted()
            board = Board(moves: moves)
            if case .ongoing = board.result, turn != board.currentTurn {
                board.forceTurn(turn)
            }
            checkResult()

        case .role(let stone):
            // 消息里的 stone 是对方（主机）执子，本端执相反颜色
            markStarted()
            myStone = stone.opponent

        case .undoRequest:
            pendingRequest = .undo

        case .restartRequest:
            pendingRequest = .restart

        case .undoAccept(let steps):
            pendingRequest = nil
            board.undo(steps: steps)
            showResult = false

        case .restartAccept:
            pendingRequest = nil
            resetBoard()

        case .decline(let reason):
            pendingRequest = nil
            showToast(reason)

        case .resign(let stone):
            board.resign(by: stone)
            showResult = true

        case .notice(let text):
            showToast(text)
        default:
            // 象棋消息由 XiangqiGameViewModel 处理
            break
        }
    }

    // MARK: - 玩家操作

    func play(row: Int, col: Int) {
        guard case .ongoing = board.result, board.currentTurn == myStone, !aiThinking else { return }
        guard board.place(row: row, col: col, stone: myStone) else { return }

        if case .bluetooth = mode {
            bt.send(.move(row: row, col: col, stone: myStone))
        } else {
            if case .ongoing = board.result { scheduleAI() }
        }
        checkResult()
    }

    func requestUndo() {
        switch mode {
        case .singlePlayer:
            aiWorkItem?.cancel()
            aiThinking = false
            let steps = board.moves.count >= 2 ? 2 : 1
            board.undo(steps: steps)
            showResult = false
        case .bluetooth:
            guard case .ongoing = board.result, !board.moves.isEmpty else { return }
            bt.send(.undoRequest)
            showToast("已请求悔棋，等待对方同意")
        }
    }

    func respond(to request: RequestKind, accept: Bool) {
        pendingRequest = nil
        guard case .bluetooth = mode else { return }
        switch request {
        case .undo:
            if accept {
                let steps = min(2, board.moves.count)
                bt.send(.undoAccept(steps: steps))
                board.undo(steps: steps)
                showResult = false
                if bt.isHost { bt.send(.sync(moves: board.moves, turn: board.currentTurn)) }
            } else {
                bt.send(.decline("对方拒绝了悔棋"))
            }
        case .restart:
            if accept {
                bt.send(.restartAccept)
                resetBoard()
            } else {
                bt.send(.decline("对方拒绝了再来一局"))
            }
        }
    }

    func requestRestart() {
        switch mode {
        case .singlePlayer:
            resetBoard()
        case .bluetooth:
            bt.send(.restartRequest)
            showToast("已请求再来一局")
        }
    }

    func resign() {
        guard case .ongoing = board.result else { return }
        board.resign(by: myStone)
        if case .bluetooth = mode {
            bt.send(.resign(stone: myStone))
        }
        showResult = true
    }

    func resetBoard() {
        aiWorkItem?.cancel()
        aiThinking = false
        board = Board()
        showResult = false
        pendingRequest = nil
        if case .bluetooth = mode, bt.isHost {
            bt.send(.sync(moves: [], turn: .black))
        }
        // 单机执白（后手）时，重开后同样由 AI 执黑先手开局
        if case .singlePlayer = mode, myStone == .white {
            scheduleAI()
        }
    }

    func leaveToMenu() {
        aiWorkItem?.cancel()
        readyTimer?.invalidate()
        readyTimer = nil
        if case .bluetooth = mode {
            bt.unbind(owner: self)
            bt.disconnect(source: "离开对局-五子棋")
        }
    }

    // MARK: - 单机 AI

    private func scheduleAI() {
        guard case .singlePlayer(let difficulty, _) = mode else { return }
        aiThinking = true
        let currentBoard = board
        let aiStone = myStone.opponent
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let move = GomokuAI.bestMove(for: aiStone, on: currentBoard, difficulty: difficulty)
            DispatchQueue.main.async {
                self.aiThinking = false
                if let move = move {
                    self.board.place(row: move.row, col: move.col, stone: aiStone)
                }
                self.checkResult()
            }
        }
        aiWorkItem = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    // MARK: - 辅助

    private func checkResult() {
        if case .ongoing = board.result { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
            // 延迟期间若已重开或悔棋导致对局重新进行，则不再弹出结算
            if case .ongoing = self.board.result { return }
            self.showResult = true
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { self.toast = nil }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: item)
    }

    var statusText: String {
        if case .win(let stone, _) = board.result {
            return "\(stone.displayName)获胜"
        }
        if case .draw = board.result { return "平局" }
        if aiThinking { return "AI 思考中…" }
        if board.currentTurn == myStone { return "轮到你（\(myStone.displayName)）" }
        return "轮到对方（\(board.currentTurn.displayName)）"
    }
}
