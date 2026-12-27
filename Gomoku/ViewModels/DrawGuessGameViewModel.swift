import Foundation
import SwiftUI

/// 你画我猜状态机：蓝牙双人轮流画，主机权威出题/计时/计分，笔画增量实时同步
final class DrawGuessGameViewModel: ObservableObject {
    @Published var state = DrawGuessState()
    @Published var toast: String?
    @Published var disconnected = false
    @Published var reconnecting = false

    private let totalRounds: Int
    private var usedWords: Set<String> = []
    private var rng = SystemRandomNumberGenerator()
    private var readyTimer: Timer?
    private var tickTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var matchStarted = false
    private let bt = BluetoothService.shared

    var isHost: Bool { bt.isHost }
    var iAmDrawer: Bool { state.drawerIsHost == bt.isHost }
    var myScore: Int { bt.isHost ? state.hostScore : state.guestScore }
    var opponentScore: Int { bt.isHost ? state.guestScore : state.hostScore }

    init(totalRounds: Int) {
        self.totalRounds = totalRounds
        state.totalRounds = totalRounds
        bindBluetooth()
        if !bt.isHost { startReadyLoop() }
    }

    deinit {
        readyTimer?.invalidate()
        tickTimer?.invalidate()
        toastWorkItem?.cancel()
    }

    // MARK: - 蓝牙绑定

    private func bindBluetooth() {
        bt.bind(owner: self,
                message: { [weak self] in self?.handle($0) },
                connected: { [weak self] in
                    guard let self = self else { return }
                    self.disconnected = false
                    self.reconnecting = false
                    if self.bt.isHost {
                        self.broadcastState()
                    } else {
                        self.bt.send(.dgReady)
                    }
                },
                disconnected: { [weak self] in
                    guard let self = self else { return }
                    self.disconnected = true
                    self.reconnecting = false
                    self.showToast("对手已断开连接")
                },
                connectFailed: { [weak self] in
                    guard let self = self else { return }
                    self.reconnecting = false
                    self.disconnected = true
                    self.showToast("重连失败，请确认两台设备都已点「重新连接」")
                })
    }

    private func startReadyLoop() {
        matchStarted = false
        readyTimer?.invalidate()
        if bt.isConnected { bt.send(.dgReady) }
        readyTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] timer in
            guard let self = self, !self.matchStarted, !self.bt.isHost else {
                timer.invalidate()
                return
            }
            if self.bt.isConnected { self.bt.send(.dgReady) }
        }
    }

    private func markStarted() {
        matchStarted = true
        readyTimer?.invalidate()
        readyTimer = nil
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .dgReady:
            guard bt.isHost else { return }
            if !matchStarted {
                matchStarted = true
                startMatch()
            } else {
                broadcastState()
            }
        case .dgState(let newState):
            markStarted()
            guard !bt.isHost else { return }
            state = newState
        case .dgStroke(let stroke):
            appendStroke(stroke)
        case .dgClear:
            state.strokes = []
        case .dgUndo:
            if !state.strokes.isEmpty { state.strokes.removeLast() }
        case .dgGuess(let text):
            guard bt.isHost else { return }
            applyGuess(text, byHost: false)
        case .dgSkip:
            guard bt.isHost else { return }
            endRound(result: "画的人放弃了本轮")
        case .dgNext:
            guard bt.isHost else { return }
            advanceRound()
        case .dgRematchRequest:
            guard bt.isHost else { return }
            startMatch()
        case .dgTick(let seconds):
            guard !bt.isHost else { return }
            state.secondsLeft = seconds
        default:
            break
        }
    }

    private func broadcastState() {
        guard bt.isConnected, bt.isHost else { return }
        bt.send(.dgState(state))
    }

    // MARK: - 主机权威流程

    private func startMatch() {
        guard bt.isHost else { return }
        usedWords = []
        state = DrawGuessState()
        state.totalRounds = totalRounds
        beginRound(round: 1)
    }

    private func beginRound(round: Int) {
        state.round = round
        state.drawerIsHost = (round % 2 == 1)
        state.word = DrawGuessWordBank.draw(excluding: usedWords, using: &rng)
        usedWords.insert(state.word)
        state.strokes = []
        state.guesses = []
        state.secondsLeft = DrawGuessRules.roundSeconds
        state.lastResult = nil
        state.phase = .drawing
        broadcastState()
        startTicking()
    }

    private func startTicking() {
        tickTimer?.invalidate()
        guard bt.isHost else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self, self.state.phase == .drawing else {
                timer.invalidate()
                return
            }
            self.state.secondsLeft -= 1
            if self.state.secondsLeft <= 0 {
                self.state.secondsLeft = 0
                self.endRound(result: "时间到，没猜出来")
            } else if self.bt.isConnected {
                self.bt.send(.dgTick(secondsLeft: self.state.secondsLeft))
            }
        }
    }

    private func endRound(result: String) {
        guard bt.isHost, state.phase == .drawing else { return }
        tickTimer?.invalidate()
        tickTimer = nil
        state.lastResult = result
        state.phase = state.isLastRound ? .finished : .roundEnd
        broadcastState()
    }

    private func advanceRound() {
        guard bt.isHost else { return }
        if state.phase == .finished {
            startMatch()
        } else if state.phase == .roundEnd {
            beginRound(round: state.round + 1)
        }
    }

    private func applyGuess(_ text: String, byHost: Bool) {
        guard bt.isHost, state.phase == .drawing else { return }
        // 只有猜的人能提交
        guard byHost != state.drawerIsHost else { return }
        let correct = DrawGuessRules.isCorrect(guess: text, word: state.word)
        state.guesses.append(DrawGuessEntry(id: UUID(), text: text, correct: correct, byHost: byHost))
        if correct {
            let gained = DrawGuessRules.guessScore(secondsLeft: state.secondsLeft)
            if byHost {
                state.hostScore += gained
                state.guestScore += DrawGuessRules.drawerScore
            } else {
                state.guestScore += gained
                state.hostScore += DrawGuessRules.drawerScore
            }
            endRound(result: "猜对了！猜的人 +\(gained) 分，画的人 +\(DrawGuessRules.drawerScore) 分")
        } else {
            broadcastState()
        }
    }

    // MARK: - 本机操作

    /// 画的人：发送一笔（或一笔的分段）并本地显示
    func sendStroke(_ stroke: DrawStroke) {
        guard state.phase == .drawing, iAmDrawer else { return }
        appendStroke(stroke)
        if bt.isConnected { bt.send(.dgStroke(stroke)) }
    }

    func clearCanvas() {
        guard state.phase == .drawing, iAmDrawer else { return }
        state.strokes = []
        if bt.isConnected { bt.send(.dgClear) }
    }

    func undoStroke() {
        guard state.phase == .drawing, iAmDrawer, !state.strokes.isEmpty else { return }
        state.strokes.removeLast()
        if bt.isConnected { bt.send(.dgUndo) }
    }

    func submitGuess(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state.phase == .drawing, !iAmDrawer, !trimmed.isEmpty else { return }
        if bt.isHost {
            applyGuess(trimmed, byHost: true)
        } else if bt.isConnected {
            bt.send(.dgGuess(trimmed))
        }
    }

    func skipRound() {
        guard state.phase == .drawing, iAmDrawer else { return }
        if bt.isHost {
            endRound(result: "画的人放弃了本轮")
        } else if bt.isConnected {
            bt.send(.dgSkip)
        }
    }

    func nextRound() {
        guard state.phase == .roundEnd || state.phase == .finished else { return }
        if bt.isHost {
            advanceRound()
        } else if bt.isConnected {
            bt.send(state.phase == .finished ? .dgRematchRequest : .dgNext)
        }
    }

    /// 合并笔画分段：同 id 追加点，新 id 新增一笔
    private func appendStroke(_ stroke: DrawStroke) {
        if let idx = state.strokes.firstIndex(where: { $0.id == stroke.id }) {
            state.strokes[idx].points.append(contentsOf: stroke.points)
        } else {
            state.strokes.append(stroke)
        }
    }

    // MARK: - 断线重连与退出

    func reconnect() {
        reconnecting = true
        disconnected = false
        if bt.isHost { bt.reconnectAsHost() } else { bt.reconnectAsGuest() }
    }

    func cancelReconnect() {
        bt.disconnect(source: "取消重连-你画我猜")
        reconnecting = false
        disconnected = true
    }

    func leaveToMenu() {
        readyTimer?.invalidate()
        readyTimer = nil
        tickTimer?.invalidate()
        tickTimer = nil
        toastWorkItem?.cancel()
        toastWorkItem = nil
        bt.unbind(owner: self)
        bt.disconnect(source: "离开对局-你画我猜")
    }

    private func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: item)
    }
}
