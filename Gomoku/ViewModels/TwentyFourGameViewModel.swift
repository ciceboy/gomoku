import Foundation
import SwiftUI

/// 24 点对局模式
enum TwentyFourGameMode: Equatable, Identifiable {
    case single(TwentyFourCalcMode)
    case bluetooth(TwentyFourNetMode, TwentyFourCalcMode)

    var id: String {
        switch self {
        case .single(let calcMode): return "single-\(calcMode.rawValue)"
        case .bluetooth(let mode, let calcMode): return "bluetooth-\(mode.rawValue)-\(calcMode.rawValue)"
        }
    }

    var calcMode: TwentyFourCalcMode {
        switch self {
        case .single(let calcMode): return calcMode
        case .bluetooth(_, let calcMode): return calcMode
        }
    }
}

/// 24 点状态机：单人挑战 + 蓝牙竞速 / 抢答（主机权威）
final class TwentyFourGameViewModel: ObservableObject {
    let mode: TwentyFourGameMode
    /// 当前计算规则：整数 / 分数。蓝牙对局以主机开局同步的规则为准
    @Published private(set) var calcMode: TwentyFourCalcMode

    @Published var puzzles: [TwentyFourPuzzle] = []
    /// 分部计算：当前桌面上的卡片（初始 4 张数字卡，逐步合并）
    @Published var terms: [TwentyFourTerm] = []
    /// 当前选中的卡片
    @Published var selectedTermID: UUID?
    /// 当前选中的运算符
    @Published var selectedOp: Character?
    /// 每一步合并记录，例如「3 × 8 = 24」
    @Published var stepLog: [String] = []
    @Published var toast: String?
    @Published var showResult = false

    // 单人
    @Published var singleIndex = 0
    @Published var singleSolved = 0
    @Published var singleSkipped = 0
    @Published var elapsed: TimeInterval = 0

    // 蓝牙
    @Published var netState: TwentyFourNetState?
    @Published var waitingStart = false
    @Published var countdown = 0
    @Published var disconnected = false
    @Published var answerTimeLeft = 0
    @Published var awaitingSync = false
    @Published var buzzedLocally = false

    private let bt = BluetoothService.shared
    private var pendingSeed = Int.random(in: 1...1_000_000)

    private var countdownTimer: Timer?
    private var tickTimer: Timer?
    private var readyTimer: Timer?
    private var startDate: Date?
    private var answerDeadline: Date?
    private var answerTurnKey: String?
    private var toastWorkItem: DispatchWorkItem?
    private var hostWatchdog: DispatchWorkItem?
    private var revealWorkItem: DispatchWorkItem?

    private struct StepSnapshot {
        let terms: [TwentyFourTerm]
        let log: [String]
    }
    private var stepUndoStack: [StepSnapshot] = []

    private var isHost: Bool { bt.isHost }
    private var localPlayer: TwentyFourPlayer { bt.isHost ? .host : .guest }

    init(mode: TwentyFourGameMode) {
        self.mode = mode
        self.calcMode = mode.calcMode
        switch mode {
        case .single(_):
            startSingle()
        case .bluetooth(_, _):
            waitingStart = true
            bindBluetooth()
            if bt.isHost {
                // 主机等待客机就绪后再发题，避免两边倒计时不同步
            } else {
                bt.send(.tfReady)
                readyTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] timer in
                    guard let self = self, self.waitingStart, !self.isHost else {
                        timer.invalidate()
                        return
                    }
                    self.bt.send(.tfReady)
                }
            }
        }
    }

    deinit {
        countdownTimer?.invalidate()
        tickTimer?.invalidate()
        readyTimer?.invalidate()
        hostWatchdog?.cancel()
        revealWorkItem?.cancel()
        toastWorkItem?.cancel()
    }

    // MARK: - 蓝牙绑定

    private func bindBluetooth() {
        guard case .bluetooth(_, _) = mode else { return }
        bt.onMessage = { [weak self] message in
            self?.handle(message)
        }
        bt.onDisconnected = { [weak self] in
            guard let self = self else { return }
            self.disconnected = true
            self.stopTickTimer()
            self.countdownTimer?.invalidate()
            self.countdown = 0
        }
        bt.onConnectFailed = { [weak self] in
            self?.disconnected = true
        }
        bt.onConnected = nil
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .tfReady:
            guard isHost, case .bluetooth(let netMode, let calcMode) = mode else { return }
            if let state = netState {
                bt.send(.tfState(state))
            } else {
                let state = TwentyFourNetState(mode: netMode, calcMode: calcMode, seed: pendingSeed, questionIndex: 0,
                                               phase: .open, actingPlayer: nil,
                                               hostScore: 0, guestScore: 0,
                                               hostCompleted: 0, guestCompleted: 0, winner: nil)
                startBluetoothMatch(with: state)
            }

        case .tfState(let state):
            guard !isHost else { return }
            receiveNetState(state)

        case .tfProgress(let completed):
            guard isHost, var state = netState, state.mode == .race, state.phase != .finished else { return }
            state.guestCompleted = max(state.guestCompleted, min(TwentyFourPuzzleFactory.countPerRound, completed))
            if state.guestCompleted >= TwentyFourPuzzleFactory.countPerRound,
               state.hostCompleted < TwentyFourPuzzleFactory.countPerRound {
                state.phase = .finished
                state.winner = .guest
            }
            updateState(state, broadcast: true)

        case .tfBuzz(let question):
            guard isHost, let state = netState, state.mode == .buzz,
                  state.phase == .open, state.questionIndex == question else { return }
            hostGrantBuzz(to: .guest)

        case .tfAnswer(let question, let correct):
            guard isHost, let state = netState, state.mode == .buzz,
                  state.questionIndex == question,
                  state.phase == .answering || state.phase == .secondChance,
                  state.actingPlayer == .guest else { return }
            hostHandleAnswer(player: .guest, correct: correct)

        case .tfRematchRequest:
            guard isHost, let state = netState, state.phase == .finished else { return }
            hostRematch()

        default:
            break
        }
    }

    // MARK: - 开局与状态同步

    private func startBluetoothMatch(with state: TwentyFourNetState) {
        waitingStart = false
        showResult = false
        awaitingSync = false
        buzzedLocally = false
        calcMode = state.calcMode
        puzzles = TwentyFourPuzzleFactory.makePuzzles(seed: state.seed, calcMode: state.calcMode)
        netState = state
        resetCalculation()
        stopTickTimer()
        countdownTimer?.invalidate()
        startCountdown()
        updateState(state, broadcast: true)
    }

    private func receiveNetState(_ state: TwentyFourNetState) {
        guard !isHost else { return }
        let isNewMatch = waitingStart || netState == nil || netState?.seed != state.seed
        if isNewMatch {
            waitingStart = false
            readyTimer?.invalidate()
            readyTimer = nil
            showResult = false
            awaitingSync = false
            buzzedLocally = false
            calcMode = state.calcMode
            puzzles = TwentyFourPuzzleFactory.makePuzzles(seed: state.seed, calcMode: state.calcMode)
            netState = state
            resetCalculation()
            stopTickTimer()
            countdownTimer?.invalidate()
            startCountdown()
            updateState(state, broadcast: false)
            return
        }
        updateState(state, broadcast: false)
    }

    private func updateState(_ newState: TwentyFourNetState, broadcast: Bool) {
        let old = netState
        netState = newState
        if old?.seed != newState.seed || old?.calcMode != newState.calcMode {
            calcMode = newState.calcMode
            puzzles = TwentyFourPuzzleFactory.makePuzzles(seed: newState.seed, calcMode: newState.calcMode)
        }
        let changedQuestion = old?.questionIndex != newState.questionIndex
        let oldRace = old.map { localRaceIndex($0) } ?? -1
        let newRace = localRaceIndex(newState)
        let phaseChanged = old?.phase != newState.phase
        let actorChanged = old?.actingPlayer != newState.actingPlayer
        if changedQuestion || oldRace != newRace || phaseChanged || actorChanged {
            resetCalculation()
            buzzedLocally = false
        }
        awaitingSync = false

        if newState.phase == .finished {
            stopTickTimer()
            countdownTimer?.invalidate()
            countdown = 0
            hostWatchdog?.cancel()
            hostWatchdog = nil
            revealWorkItem?.cancel()
            revealWorkItem = nil
            showResult = true
        } else {
            syncAnswerDeadline(for: newState)
        }
        if broadcast && isHost {
            bt.send(.tfState(newState))
        }
    }

    private func localRaceIndex(_ state: TwentyFourNetState) -> Int {
        localPlayer == .host ? state.hostCompleted : state.guestCompleted
    }

    // MARK: - 倒计时 / 计时

    private func startCountdown() {
        countdown = 3
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            if self.countdown > 1 {
                self.countdown -= 1
            } else {
                self.countdown = 0
                timer.invalidate()
                self.countdownTimer = nil
                self.startElapsedTimer()
                self.syncAnswerDeadlineIfNeeded()
            }
        }
    }

    private func startElapsedTimer() {
        tickTimer?.invalidate()
        elapsed = 0
        startDate = Date()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if let start = self.startDate {
                self.elapsed = Date().timeIntervalSince(start)
            }
            if let deadline = self.answerDeadline {
                let left = deadline.timeIntervalSinceNow
                self.answerTimeLeft = max(0, Int(ceil(left)))
                if left <= 0 {
                    self.answerDeadline = nil
                    self.answerTimeLeft = 0
                    self.handleLocalAnswerTimeout()
                }
            }
        }
    }

    private func stopTickTimer() {
        tickTimer?.invalidate()
        tickTimer = nil
        startDate = nil
        answerDeadline = nil
        answerTurnKey = nil
        answerTimeLeft = 0
    }

    private func syncAnswerDeadlineIfNeeded() {
        if let state = netState {
            syncAnswerDeadline(for: state)
        }
    }

    private func syncAnswerDeadline(for state: TwentyFourNetState) {
        guard state.mode == .buzz,
              (state.phase == .answering || state.phase == .secondChance),
              state.actingPlayer == localPlayer else {
            answerTurnKey = nil
            answerDeadline = nil
            answerTimeLeft = 0
            return
        }
        let key = "\(state.questionIndex)-\(state.phase.rawValue)-\(localPlayer.rawValue)"
        if key != answerTurnKey {
            answerTurnKey = key
            let seconds: TimeInterval = state.phase == .answering ? 15 : 10
            answerDeadline = Date().addingTimeInterval(seconds)
            answerTimeLeft = Int(seconds)
        }
    }

    private func handleLocalAnswerTimeout() {
        guard case .bluetooth(.buzz, _) = mode,
              let state = netState,
              state.phase == .answering || state.phase == .secondChance,
              state.actingPlayer == localPlayer,
              countdown == 0, !showResult else { return }
        answerTurnKey = nil
        resetCalculation()
        if isHost {
            hostHandleAnswer(player: .host, correct: false)
        } else {
            awaitingSync = true
            bt.send(.tfAnswer(question: state.questionIndex, correct: false))
        }
        showToast("超时未作答")
    }

    // MARK: - 抢答（主机权威）

    private func hostGrantBuzz(to player: TwentyFourPlayer) {
        guard isHost, var state = netState, state.mode == .buzz, state.phase == .open else { return }
        state.phase = .answering
        state.actingPlayer = player
        updateState(state, broadcast: true)
        scheduleHostWatchdog(after: 15.8, player: player,
                             question: state.questionIndex, phase: .answering)
    }

    private func scheduleHostWatchdog(after seconds: TimeInterval, player: TwentyFourPlayer,
                                      question: Int, phase: TwentyFourBuzzPhase) {
        hostWatchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, let state = self.netState, self.isHost else { return }
            guard state.mode == .buzz, state.questionIndex == question,
                  state.phase == phase, state.actingPlayer == player else { return }
            self.hostHandleAnswer(player: player, correct: false)
        }
        hostWatchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func hostHandleAnswer(player: TwentyFourPlayer, correct: Bool) {
        guard isHost, var state = netState, state.mode == .buzz else { return }
        guard state.phase == .answering || state.phase == .secondChance,
              state.actingPlayer == player else { return }
        hostWatchdog?.cancel()
        hostWatchdog = nil

        if correct {
            if player == .host { state.hostScore += 1 } else { state.guestScore += 1 }
            if state.questionIndex + 1 >= TwentyFourPuzzleFactory.countPerRound {
                state.phase = .finished
                state.actingPlayer = nil
                state.winner = winnerByScore(state)
                updateState(state, broadcast: true)
            } else {
                state.questionIndex += 1
                state.phase = .open
                state.actingPlayer = nil
                updateState(state, broadcast: true)
            }
        } else if state.phase == .answering {
            state.phase = .secondChance
            state.actingPlayer = player.opposite
            updateState(state, broadcast: true)
            scheduleHostWatchdog(after: 10.8, player: player.opposite,
                                 question: state.questionIndex, phase: .secondChance)
        } else {
            state.phase = .reveal
            state.actingPlayer = nil
            updateState(state, broadcast: true)
            let q = state.questionIndex
            revealWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.hostAdvanceAfterReveal(question: q)
            }
            revealWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
        }
    }

    private func hostAdvanceAfterReveal(question: Int) {
        guard isHost, var state = netState, state.mode == .buzz,
              state.phase == .reveal, state.questionIndex == question else { return }
        if state.questionIndex + 1 >= TwentyFourPuzzleFactory.countPerRound {
            state.phase = .finished
            state.actingPlayer = nil
            state.winner = winnerByScore(state)
        } else {
            state.questionIndex += 1
            state.phase = .open
            state.actingPlayer = nil
        }
        updateState(state, broadcast: true)
    }

    private func winnerByScore(_ state: TwentyFourNetState) -> TwentyFourPlayer? {
        if state.hostScore > state.guestScore { return .host }
        if state.guestScore > state.hostScore { return .guest }
        return nil
    }

    private func hostRematch() {
        guard isHost, case .bluetooth(let netMode, let calcMode) = mode else { return }
        let seed = Int.random(in: 1...1_000_000)
        let state = TwentyFourNetState(mode: netMode, calcMode: calcMode, seed: seed, questionIndex: 0,
                                       phase: .open, actingPlayer: nil,
                                       hostScore: 0, guestScore: 0,
                                       hostCompleted: 0, guestCompleted: 0, winner: nil)
        showResult = false
        resetCalculation()
        awaitingSync = false
        buzzedLocally = false
        netState = nil
        self.calcMode = calcMode
        puzzles = TwentyFourPuzzleFactory.makePuzzles(seed: seed, calcMode: calcMode)
        stopTickTimer()
        countdownTimer?.invalidate()
        startCountdown()
        updateState(state, broadcast: true)
    }

    // MARK: - 单人模式

    private func startSingle() {
        puzzles = TwentyFourPuzzleFactory.makePuzzles(seed: Int.random(in: 1...1_000_000),
                                                      calcMode: calcMode)
        singleIndex = 0
        singleSolved = 0
        singleSkipped = 0
        resetCalculation()
        showResult = false
        stopTickTimer()
        startElapsedTimer()
    }

    private func finishSingle() {
        stopTickTimer()
        showResult = true
    }

    func skipSingle() {
        guard case .single(_) = mode, !showResult else { return }
        singleSkipped += 1
        if singleIndex + 1 >= puzzles.count {
            finishSingle()
        } else {
            singleIndex += 1
        }
        resetCalculation()
    }

    func rematch() {
        switch mode {
        case .single(_):
            startSingle()
        case .bluetooth(_, _):
            if isHost {
                hostRematch()
            } else {
                awaitingSync = true
                showToast("已请求再来一局，等待主机开始")
                bt.send(.tfRematchRequest)
            }
        }
    }

    // MARK: - 玩家输入

    private func handleCorrectExpression() {
        switch mode {
        case .single(_):
            singleSolved += 1
            if singleIndex + 1 >= puzzles.count {
                finishSingle()
            } else {
                singleIndex += 1
                resetCalculation()
                showToast("答对了！")
            }
        case .bluetooth(let netMode, _):
            switch netMode {
            case .race:
                resetCalculation()
                guard let state = netState else { return }
                if isHost {
                    var next = state
                    next.hostCompleted = min(TwentyFourPuzzleFactory.countPerRound, next.hostCompleted + 1)
                    if next.hostCompleted >= TwentyFourPuzzleFactory.countPerRound {
                        next.phase = .finished
                        next.winner = .host
                    }
                    updateState(next, broadcast: true)
                } else {
                    awaitingSync = true
                    let completed = min(TwentyFourPuzzleFactory.countPerRound, state.guestCompleted + 1)
                    bt.send(.tfProgress(completed: completed))
                }
            case .buzz:
                resetCalculation()
                submitBuzzAnswer(correct: true)
                showToast("答对了！")
            }
        }
    }

    private func submitBuzzAnswer(correct: Bool) {
        guard let state = netState, state.mode == .buzz else { return }
        if isHost {
            hostHandleAnswer(player: .host, correct: correct)
        } else {
            awaitingSync = true
            bt.send(.tfAnswer(question: state.questionIndex, correct: correct))
        }
    }

    // MARK: - 分部计算输入

    /// 新题或重来时重置为四张初始数字卡
    func resetCalculation() {
        let numbers = currentPuzzle?.numbers ?? []
        terms = TwentyFourStepEngine.initialTerms(for: numbers)
        selectedTermID = nil
        selectedOp = nil
        stepLog = []
        stepUndoStack = []
    }

    /// 重来：清空已合并的步骤，回到四张数字卡
    func resetCalc() {
        guard canInput else { return }
        resetCalculation()
    }

    var canUndo: Bool {
        canInput && !stepUndoStack.isEmpty
    }

    var canReset: Bool {
        guard canInput else { return false }
        return !stepUndoStack.isEmpty || selectedTermID != nil || selectedOp != nil
    }

    var logText: String {
        stepLog.joined(separator: "   ")
    }

    var stepHint: String? {
        guard canInput else { return nil }
        if terms.count == 1 {
            return "只剩一个结果，不是 24 可撤销调整"
        }
        if selectedTermID != nil && selectedOp == nil {
            return "再点一个运算符"
        }
        if selectedOp != nil {
            return "再点另一张数字卡"
        }
        return nil
    }

    func tapTerm(_ id: UUID) {
        guard canInput, let tapped = terms.first(where: { $0.id == id }) else { return }
        if let op = selectedOp, let firstID = selectedTermID {
            guard let first = terms.first(where: { $0.id == firstID }) else {
                selectedTermID = nil
                selectedOp = nil
                return
            }
            if firstID == id {
                selectedTermID = nil
                selectedOp = nil
                return
            }
            merge(first, tapped, op: op)
        } else if selectedTermID == id {
            selectedTermID = nil
        } else {
            selectedTermID = id
            selectedOp = nil
        }
    }

    func selectOperator(_ c: Character) {
        guard canInput else { return }
        guard let selected = selectedTermID,
              terms.contains(where: { $0.id == selected }) else {
            showToast("先点一张数字卡")
            return
        }
        selectedOp = c
    }

    private func merge(_ a: TwentyFourTerm, _ b: TwentyFourTerm, op: Character) {
        guard let ia = terms.firstIndex(where: { $0.id == a.id }),
              let ib = terms.firstIndex(where: { $0.id == b.id }) else { return }
        do {
            let result = try TwentyFourStepEngine.merge(a, b, op: op, calcMode: calcMode)
            stepUndoStack.append(StepSnapshot(terms: terms, log: stepLog))
            if stepUndoStack.count > 20 { stepUndoStack.removeFirst() }
            let low = min(ia, ib), high = max(ia, ib)
            var next = terms
            next.remove(at: high)
            next.remove(at: low)
            next.insert(result, at: low)
            terms = next
            stepLog.append("\(a.expression) \(TwentyFourStepEngine.symbol(for: op)) \(b.expression) = \(result.displayValue)")
            selectedTermID = nil
            selectedOp = nil
            if terms.count == 1 {
                let puzzle = currentPuzzle ?? TwentyFourPuzzle(numbers: [])
                if TwentyFourStepEngine.checkFinal(terms: terms, puzzle: puzzle) == .correct {
                    handleCorrectExpression()
                } else {
                    showToast("结果是 \(result.displayValue)，不是 24，可撤销调整")
                }
            }
        } catch let error as TwentyFourStepError {
            selectedOp = nil
            switch error {
            case .divisionByZero:
                showToast("不能除以 0")
            case .notInteger:
                showToast("只能用整数计算，除法必须整除")
            case .invalidOperator:
                break
            }
        } catch {
            selectedOp = nil
        }
    }

    func undoStep() {
        guard canInput, let snap = stepUndoStack.popLast() else { return }
        terms = snap.terms
        stepLog = snap.log
        selectedTermID = nil
        selectedOp = nil
    }

    func buzzTapped() {
        guard canBuzz, let state = netState else { return }
        if isHost {
            hostGrantBuzz(to: .host)
        } else {
            buzzedLocally = true
            bt.send(.tfBuzz(question: state.questionIndex))
        }
    }

    // MARK: - 界面派生状态

    var currentPuzzle: TwentyFourPuzzle? {
        guard !puzzles.isEmpty else { return nil }
        switch mode {
        case .single(_):
            guard singleIndex >= 0, singleIndex < puzzles.count else { return nil }
            return puzzles[singleIndex]
        case .bluetooth(_, _):
            guard let state = netState, state.phase != .finished else { return nil }
            let index = state.mode == .race ? localRaceIndex(state) : state.questionIndex
            guard index >= 0, index < puzzles.count else { return nil }
            return puzzles[index]
        }
    }

    var canInput: Bool {
        guard !showResult, countdown == 0, !disconnected, !awaitingSync else { return false }
        switch mode {
        case .single(_):
            return singleIndex < puzzles.count
        case .bluetooth(let netMode, _):
            guard let state = netState else { return false }
            switch netMode {
            case .race:
                return state.phase == .open && localRaceIndex(state) < TwentyFourPuzzleFactory.countPerRound
                    && state.winner == nil
            case .buzz:
                guard state.phase == .answering || state.phase == .secondChance else { return false }
                return state.actingPlayer == localPlayer
            }
        }
    }

    var canBuzz: Bool {
        guard !disconnected, !awaitingSync, !buzzedLocally, countdown == 0, !showResult else { return false }
        guard case .bluetooth(.buzz, _) = mode, let state = netState else { return false }
        return state.phase == .open && state.questionIndex < puzzles.count
    }

    /// 是否展示键盘（等待同步时保持显示但置灰，避免闪烁）
    var keypadActive: Bool {
        guard !showResult, countdown == 0, !disconnected else { return false }
        switch mode {
        case .single(_):
            return true
        case .bluetooth(let netMode, _):
            guard let state = netState else { return false }
            switch netMode {
            case .race:
                return state.phase == .open && state.winner == nil
                    && localRaceIndex(state) < TwentyFourPuzzleFactory.countPerRound
            case .buzz:
                guard state.phase == .answering || state.phase == .secondChance else { return false }
                return state.actingPlayer == localPlayer
            }
        }
    }

    var isHostSide: Bool { isHost }

    var rematchTitle: String {
        switch mode {
        case .single(_): return "再来一局"
        case .bluetooth(_, _): return isHost ? "再来一局" : "请求再来一局"
        }
    }

    var canRematch: Bool {
        switch mode {
        case .single(_): return true
        case .bluetooth(_, _): return isHost || !awaitingSync
        }
    }

    var buzzPhase: TwentyFourBuzzPhase? {
        guard case .bluetooth(.buzz, _) = mode else { return nil }
        return netState?.phase
    }

    var progressText: String {
        switch mode {
        case .single(_):
            let idx = min(singleIndex + 1, max(puzzles.count, 1))
            return "第 \(idx)/\(puzzles.count) 题 · 已答对 \(singleSolved)"
        case .bluetooth(.race, _):
            guard let state = netState else { return "" }
            let mine = isHost ? state.hostCompleted : state.guestCompleted
            let opp = isHost ? state.guestCompleted : state.hostCompleted
            return "你 \(mine)/10 · 对方 \(opp)/10"
        case .bluetooth(.buzz, _):
            guard let state = netState else { return "" }
            let mine = isHost ? state.hostScore : state.guestScore
            let opp = isHost ? state.guestScore : state.hostScore
            let q = min(state.questionIndex + 1, TwentyFourPuzzleFactory.countPerRound)
            return "第 \(q)/10 题 · 你 \(mine) : \(opp) 对方"
        }
    }

    var phaseHint: String? {
        guard case .bluetooth(.buzz, _) = mode, let state = netState else { return nil }
        switch state.phase {
        case .open:
            return countdown > 0 ? "倒计时结束后开始抢答" : "手快有！点击「抢答」获得作答权"
        case .answering:
            return state.actingPlayer == localPlayer
                ? "你抢到了！请在 \(answerTimeLeft) 秒内作答"
                : "对方抢答中，等待作答…"
        case .secondChance:
            return state.actingPlayer == localPlayer
                ? "对方答错了，轮到你在 \(answerTimeLeft) 秒内作答"
                : "等待对方补答…"
        case .reveal:
            return "正确答案：\(revealAnswerText ?? "—")"
        case .finished:
            return nil
        case .waiting:
            return "等待开始…"
        }
    }

    var revealAnswerText: String? {
        guard let puzzle = currentPuzzle else { return nil }
        return TwentyFourSolver.solution(for: puzzle.numbers, calcMode: calcMode)
    }

    var isSingle: Bool {
        if case .single(_) = mode { return true }
        return false
    }

    var modeTitle: String {
        let base: String
        switch mode {
        case .single(_): base = "单人挑战"
        case .bluetooth(.race, _): base = "蓝牙竞速"
        case .bluetooth(.buzz, _): base = "蓝牙抢答"
        }
        return "\(base) · \(calcMode.displayName)"
    }

    var resultTitle: String {
        switch mode {
        case .single(_):
            return "挑战完成"
        case .bluetooth(_, _):
            guard let state = netState else { return "对局结束" }
            if let winner = state.winner {
                return winner == localPlayer ? "你赢了！" : "对方获胜"
            }
            return "平局"
        }
    }

    var resultSubtitle: String {
        switch mode {
        case .single(_):
            return "答对 \(singleSolved)/\(puzzles.count) 题 · 跳过 \(singleSkipped) 题 · 用时 \(formattedTime(elapsed))"
        case .bluetooth(let netMode, _):
            guard let state = netState else { return "" }
            switch netMode {
            case .race:
                let mine = isHost ? state.hostCompleted : state.guestCompleted
                let opp = isHost ? state.guestCompleted : state.hostCompleted
                return "你完成 \(mine)/10 · 对方完成 \(opp)/10"
            case .buzz:
                let mine = isHost ? state.hostScore : state.guestScore
                let opp = isHost ? state.guestScore : state.hostScore
                return "你 \(mine) 分 · 对方 \(opp) 分"
            }
        }
    }

    func formattedTime(_ t: TimeInterval) -> String {
        let total = max(0, Int(t.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.toast = nil
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    func leaveToMenu() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        stopTickTimer()
        readyTimer?.invalidate()
        readyTimer = nil
        hostWatchdog?.cancel()
        hostWatchdog = nil
        revealWorkItem?.cancel()
        revealWorkItem = nil
        toastWorkItem?.cancel()
        toastWorkItem = nil
        if case .bluetooth(_, _) = mode {
            bt.onMessage = nil
            bt.onConnected = nil
            bt.onDisconnected = nil
            bt.onConnectFailed = nil
            bt.disconnect()
        }
    }
}
