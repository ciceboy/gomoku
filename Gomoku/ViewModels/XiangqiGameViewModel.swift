import Foundation
import SwiftUI

/// 中国象棋对局状态机：协调棋盘、单机 AI 与蓝牙对战
final class XiangqiGameViewModel: ObservableObject {
    @Published var board = XiangqiBoard()
    @Published var mode: XiangqiGameMode
    @Published var mySide: XiangqiSide
    @Published var selected: XiangqiCoord?
    @Published var aiThinking = false
    @Published var pendingRequest: RequestKind?
    @Published var toast: String?
    @Published var showResult = false
    @Published var disconnected = false
    @Published var reconnecting = false

    /// 当前棋盘上被将军的一方（由棋盘实时推导，单机与蓝牙两端一致）
    var checkSide: XiangqiSide? {
        let redChecked = board.isInCheck(side: .red)
        let blackChecked = board.isInCheck(side: .black)
        if redChecked && blackChecked { return board.currentTurn }
        if redChecked { return .red }
        if blackChecked { return .black }
        return nil
    }
    private var lastCheckSide: XiangqiSide?

    private var aiWorkItem: DispatchWorkItem?
    private var toastWorkItem: DispatchWorkItem?
    private var readyTimer: Timer?
    private var matchStarted = false
    private let bt = BluetoothService.shared

    init(mode: XiangqiGameMode) {
        self.mode = mode
        switch mode {
        case .singlePlayer(_, let humanSide):
            self.mySide = humanSide
        case .bluetooth:
            self.mySide = bt.isHost ? .red : .black
        }
        bindBluetooth()
        // 蓝牙：客机进入对局后周期性发送就绪，主机收到后再下发角色与棋盘，
        // 避免客机界面尚未绑定回调时主机抢先发送导致开局消息丢失。
        if case .bluetooth = mode, !bt.isHost {
            startReadyLoop()
        }
        // 单机执黑（后手）时 AI 执红先手开局
        if case .singlePlayer = mode, mySide == .black {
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
                    // 断线重连成功：主机重新分配角色并同步断点
                    self.mySide = .red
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
        bt.send(.xiangqiRole(side: .red))
        bt.send(.xiangqiSync(moves: board.moves, turn: board.currentTurn))
    }

    func reconnect() {
        guard case .bluetooth = mode else { return }
        reconnecting = true
        disconnected = false
        if bt.isHost { bt.reconnectAsHost() } else { bt.reconnectAsGuest() }
    }

    func cancelReconnect() {
        bt.disconnect(source: "取消重连-象棋")
        reconnecting = false
        disconnected = true
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .ready:
            // 客机就绪：主机下发角色与当前棋盘（幂等，可重复同步）
            guard bt.isHost else { return }
            matchStarted = true
            mySide = .red
            sendOpeningSync()

        case .xiangqiMove(let fr, let fc, let tr, let tc):
            if board.move(fromRow: fr, fromCol: fc, toRow: tr, toCol: tc) {
                checkResult()
            }

        case .xiangqiSync(let moves, let turn):
            markStarted()
            board = XiangqiBoard(moves: moves)
            if case .ongoing = board.result, turn != board.currentTurn {
                board.forceTurn(turn)
            }
            checkResult()

        case .xiangqiRole(let side):
            markStarted()
            mySide = side.opponent

        case .undoRequest:
            pendingRequest = .undo
        case .restartRequest:
            pendingRequest = .restart
        case .undoAccept(let steps):
            pendingRequest = nil
            board.undo(steps: steps)
            refreshCheckState()
            showResult = false
        case .restartAccept:
            pendingRequest = nil
            resetBoard()
        case .decline(let reason):
            pendingRequest = nil
            showToast(reason)
        case .xiangqiResign(let side):
            board.resign(by: side)
            refreshCheckState()
            showResult = true
        case .notice(let text):
            showToast(text)
        default:
            // 五子棋消息由 GameViewModel 处理
            break
        }
    }

    // MARK: - 玩家操作

    func tap(row: Int, col: Int) {
        guard case .ongoing = board.result, board.currentTurn == mySide, !aiThinking,
              pendingRequest == nil, !disconnected, !reconnecting else { return }
        if let sel = selected {
            if sel.row == row && sel.col == col {
                selected = nil
                return
            }
            // 点到己方棋子：切换选中，绝不尝试吃自己的子
            if let p = board.piece(at: row, col: col), p.side == mySide {
                selected = XiangqiCoord(row: row, col: col)
                return
            }
            if board.move(fromRow: sel.row, fromCol: sel.col, toRow: row, toCol: col) {
                selected = nil
                afterMyMove()
                return
            }
        }
        // 若点中己方棋子，则改为选中它
        if let p = board.piece(at: row, col: col), p.side == mySide {
            selected = XiangqiCoord(row: row, col: col)
        } else {
            selected = nil
        }
    }

    private func afterMyMove() {
        if case .bluetooth = mode, let last = board.moves.last {
            bt.send(.xiangqiMove(fromRow: last.fromRow, fromCol: last.fromCol,
                                 toRow: last.toRow, toCol: last.toCol))
        } else {
            if case .ongoing = board.result { scheduleAI() }
        }
        checkResult()
    }

    /// 当前选中棋子的合法落点
    var legalTargetsForSelection: [XiangqiCoord] {
        guard let sel = selected, board.currentTurn == mySide, !aiThinking else { return [] }
        return board.pseudoLegalMoves(from: sel).filter { board.isLegal($0) }.map {
            XiangqiCoord(row: $0.toRow, col: $0.toCol)
        }
    }

    func requestUndo() {
        switch mode {
        case .singlePlayer:
            aiWorkItem?.cancel()
            aiThinking = false
            selected = nil
            let steps = board.moves.count >= 2 ? 2 : 1
            board.undo(steps: steps)
            refreshCheckState()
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
                refreshCheckState()
                showResult = false
                if bt.isHost { bt.send(.xiangqiSync(moves: board.moves, turn: board.currentTurn)) }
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
        board.resign(by: mySide)
        refreshCheckState()
        if case .bluetooth = mode { bt.send(.xiangqiResign(side: mySide)) }
        showResult = true
    }

    func resetBoard() {
        aiWorkItem?.cancel()
        aiThinking = false
        selected = nil
        board = XiangqiBoard()
        refreshCheckState()
        showResult = false
        pendingRequest = nil
        if case .bluetooth = mode, bt.isHost {
            bt.send(.xiangqiSync(moves: [], turn: .red))
        }
        if case .singlePlayer = mode, mySide == .black { scheduleAI() }
    }

    func leaveToMenu() {
        aiWorkItem?.cancel()
        readyTimer?.invalidate()
        readyTimer = nil
        if case .bluetooth = mode {
            bt.unbind(owner: self)
            bt.disconnect(source: "离开对局-象棋")
        }
    }

    // MARK: - 单机 AI

    private func scheduleAI() {
        guard case .singlePlayer(let difficulty, _) = mode else { return }
        aiThinking = true
        let currentBoard = board
        let aiSide = mySide.opponent
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let move = XiangqiAI.bestMove(for: aiSide, on: currentBoard, difficulty: difficulty)
            DispatchQueue.main.async {
                self.aiThinking = false
                if let move = move { self.board.apply(move) }
                self.checkResult()
            }
        }
        aiWorkItem = item
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    /// 每次棋盘变化后刷新将军提示：仅当「从未将军」变为「被将军」时弹一次「将军！」，
    /// 避免界面重绘、蓝牙同步重发时反复弹窗。
    private func refreshCheckState() {
        let now = checkSide
        let newlyChecked = now != nil && lastCheckSide == nil
        lastCheckSide = now
        if newlyChecked, case .ongoing = board.result {
            showToast("将军！")
        }
    }

    private func checkResult() {
        refreshCheckState()
        if case .ongoing = board.result { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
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
        switch board.result {
        case .win(let side, let reason): return "\(side.displayName)获胜（\(reason)）"
        case .draw: return "和棋"
        case .ongoing:
            if let check = checkSide {
                return check == mySide ? "将军！请解将" : "将军！对方需解将"
            }
            if aiThinking { return "AI 思考中…" }
            if board.currentTurn == mySide { return "轮到你（\(mySide.displayName)）" }
            return "轮到对方（\(board.currentTurn.displayName)）"
        }
    }
}
