import Foundation
import SwiftUI

/// 弓箭对决状态机：单人（3 血对决 + 5 档 AI）与蓝牙（10 局 + 5:5 加赛）
final class ArcheryGameViewModel: ObservableObject {
    let mode: ArcheryGameMode

    @Published private(set) var state: ArcheryMatchState?
    @Published var waitingStart = false
    @Published var disconnected = false
    @Published var isFlying = false
    @Published var arrowPosition: ArcheryPoint?
    @Published var arrowAngle: Double = 0
    @Published var hitMarker: ArcheryPoint?
    @Published var hitSide: ArcherySide?
    /// 正在拉弓时的瞄准角度（弧度，屏幕坐标）与力度（0~1），仅用于在射手身上绘制弓与箭
    @Published var aimAngle: Double?
    @Published var aimPower: Double = 0
    @Published var toast: String?
    @Published var showResult = false
    @Published var awaitingSync = false

    private let bt = BluetoothService.shared
    private var pendingShot: ArcheryShot?

    private var flightTimer: Timer?
    private var flightPath: [ArcheryPoint] = []
    private var flightStart: Date?
    private var flightDuration: Double = 0.2

    private var readyTimer: Timer?
    private var nextRoundWorkItem: DispatchWorkItem?
    private var toastWorkItem: DispatchWorkItem?
    private var aiToken = UUID()

    var difficulty: ArcheryDifficulty? {
        if case .single(let d) = mode { return d }
        return nil
    }

    var isSingle: Bool {
        if case .single = mode { return true }
        return false
    }

    var mySide: ArcherySide {
        if isSingle { return .host }
        return bt.isHost ? .host : .guest
    }

    var isHostSide: Bool {
        if isSingle { return true }
        return bt.isHost
    }

    init(mode: ArcheryGameMode) {
        self.mode = mode
        switch mode {
        case .single(let difficulty):
            startSingle(difficulty: difficulty)
        case .bluetooth:
            waitingStart = true
            bindBluetooth()
            if !bt.isHost {
                bt.send(.archeryReady)
                readyTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] timer in
                    guard let self = self, self.waitingStart, !self.isHostSide else {
                        timer.invalidate()
                        return
                    }
                    self.bt.send(.archeryReady)
                }
            }
        }
    }

    deinit {
        flightTimer?.invalidate()
        readyTimer?.invalidate()
        nextRoundWorkItem?.cancel()
        toastWorkItem?.cancel()
    }

    // MARK: - 蓝牙绑定

    private func bindBluetooth() {
        guard case .bluetooth = mode else { return }
        bt.onMessage = { [weak self] message in
            self?.handle(message)
        }
        bt.onDisconnected = { [weak self] in
            self?.handleDisconnected()
        }
        bt.onConnectFailed = { [weak self] in
            self?.handleDisconnected()
        }
        bt.onConnected = nil
    }

    private func handleDisconnected() {
        disconnected = true
        awaitingSync = false
        nextRoundWorkItem?.cancel()
        nextRoundWorkItem = nil
        readyTimer?.invalidate()
        resetFlight()
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .archeryReady:
            guard isHostSide else { return }
            if let s = state {
                bt.send(.archeryState(s))
            } else {
                beginHostMatch()
            }

        case .archeryState(let newState):
            guard !isHostSide else { return }
            receiveState(newState)

        case .archeryShot(let round, let shooter, let vx, let vy):
            guard let s = state,
                  s.roundIndex == round, s.phase == .aiming,
                  s.turn == shooter, !isFlying else { return }
            let shot = ArcheryShot(vx: vx, vy: vy)
            if isHostSide {
                // 主机权威：接收客机出手并结算
                guard shooter == .guest else { return }
                isFlying = true
                hitMarker = nil
                hitSide = nil
                startFlight(shot: shot, shooter: shooter) { [weak self] outcome in
                    self?.hostApplyFlight(shooter: shooter, outcome: outcome)
                }
            } else {
                // 客机：播放主机射来的箭，结果以随后收到的状态为准
                guard shooter == .host else { return }
                isFlying = true
                hitMarker = nil
                hitSide = nil
                startFlight(shot: shot, shooter: shooter) { _ in }
            }

        case .archeryRematchRequest:
            guard isHostSide, state?.phase == .finished else { return }
            beginHostMatch()

        default:
            break
        }
    }

    // MARK: - 开局与状态同步

    private func startSingle(difficulty: ArcheryDifficulty) {
        let seed = Int.random(in: 1...1_000_000)
        let obstacles = ArcheryObstacleFactory.generate(seed: seed, round: 1, difficulty: difficulty)
        let s = ArcheryMatchState(seed: seed, roundIndex: 1, phase: .aiming, turn: .host,
                                  hostHP: ArcheryRules.startingHP, guestHP: ArcheryRules.startingHP,
                                  hostRoundsWon: 0, guestRoundsWon: 0,
                                  obstacles: obstacles, winner: nil)
        resetAllTransient()
        state = s
        showResult = false
    }

    private func beginHostMatch() {
        let seed = Int.random(in: 1...1_000_000)
        let obstacles = ArcheryObstacleFactory.generate(seed: seed, round: 1, difficulty: nil)
        let s = ArcheryMatchState(seed: seed, roundIndex: 1, phase: .aiming, turn: .host,
                                  hostHP: ArcheryRules.startingHP, guestHP: ArcheryRules.startingHP,
                                  hostRoundsWon: 0, guestRoundsWon: 0,
                                  obstacles: obstacles, winner: nil)
        waitingStart = false
        showResult = false
        awaitingSync = false
        resetAllTransient()
        state = s
        updateState(s, broadcast: true)
    }

    private func receiveState(_ newState: ArcheryMatchState) {
        guard !isHostSide else { return }
        let isNewMatch = state == nil || state?.seed != newState.seed
        waitingStart = false
        if isNewMatch {
            showResult = false
            awaitingSync = false
            resetAllTransient()
            nextRoundWorkItem?.cancel()
            nextRoundWorkItem = nil
        }
        updateState(newState, broadcast: false)
    }

    private func updateState(_ newState: ArcheryMatchState, broadcast: Bool) {
        let old = state
        state = newState
        awaitingSync = false

        if let old = old, old.roundIndex != newState.roundIndex {
            resetAllTransient()
        }

        if newState.phase == .finished {
            showResult = true
            nextRoundWorkItem?.cancel()
            nextRoundWorkItem = nil
            resetFlight()
        }
        if broadcast && isHostSide {
            bt.send(.archeryState(newState))
        }
    }

    private func resetAllTransient() {
        resetFlight()
        hitMarker = nil
        hitSide = nil
        aimAngle = nil
        aimPower = 0
        pendingShot = nil
        aiToken = UUID()
    }

    private func resetFlight() {
        flightTimer?.invalidate()
        flightTimer = nil
        arrowPosition = nil
        flightPath = []
        flightStart = nil
        isFlying = false
    }

    // MARK: - 本地操作

    var canShoot: Bool {
        guard !showResult, !disconnected, !awaitingSync, !isFlying else { return false }
        if case .bluetooth = mode, waitingStart { return false }
        guard let s = state, s.phase == .aiming, s.turn == mySide else { return false }
        return true
    }

    func updateAim(dragX: Double, dragY: Double) {
        guard canShoot else {
            pendingShot = nil
            aimAngle = nil
            aimPower = 0
            return
        }
        let length = hypot(dragX, dragY)
        guard length > 0.004 else {
            pendingShot = nil
            aimAngle = nil
            aimPower = 0
            return
        }
        // 方向 = 拖动的反方向；力度 = 拖动长度（未达到发射阈值时也先显示弓和箭）
        aimAngle = atan2(-dragY, -dragX)
        aimPower = ArcheryEngine.dragPower(dragX: dragX, dragY: dragY)
        pendingShot = ArcheryEngine.makeShot(dragX: dragX, dragY: dragY)
    }

    func cancelAim() {
        pendingShot = nil
        aimAngle = nil
        aimPower = 0
    }

    func fireAim(dragX: Double, dragY: Double) {
        guard canShoot else { return }
        guard let shot = ArcheryEngine.makeShot(dragX: dragX, dragY: dragY) else {
            cancelAim()
            showToast("再拉远一点")
            return
        }
        pendingShot = nil
        aimAngle = nil
        aimPower = 0
        fireShot(shot, shooter: mySide)
    }

    private func fireShot(_ shot: ArcheryShot, shooter: ArcherySide) {
        guard let s = state, s.phase == .aiming, s.turn == shooter, !isFlying else { return }
        hitMarker = nil
        hitSide = nil
        aimAngle = nil
        aimPower = 0
        pendingShot = nil
        isFlying = true

        if case .bluetooth = mode {
            bt.send(.archeryShot(round: s.roundIndex, shooter: shooter, vx: shot.vx, vy: shot.vy))
            if !isHostSide && shooter == mySide {
                awaitingSync = true
            }
        }

        startFlight(shot: shot, shooter: shooter) { [weak self] outcome in
            self?.flightFinished(shooter: shooter, outcome: outcome)
        }
    }

    private func flightFinished(shooter: ArcherySide, outcome: ArcheryOutcome) {
        switch mode {
        case .single:
            applySingleOutcome(shooter: shooter, outcome: outcome)
        case .bluetooth:
            if isHostSide {
                hostApplyFlight(shooter: shooter, outcome: outcome)
            }
            // 客机只播放动画，等待主机广播权威状态
        }
    }

    private func applySingleOutcome(shooter: ArcherySide, outcome: ArcheryOutcome) {
        guard let s = state else { return }
        let hit = isHit(outcome)
        var next = ArcheryRules.applyingShot(to: s, shooter: shooter, hit: hit, isBluetooth: false)
        next.phase = next.hostHP == 0 || next.guestHP == 0 ? .finished : .aiming
        isFlying = false
        state = next
        if next.phase == .finished {
            showResult = true
        } else if next.turn == .guest {
            scheduleAIShotIfNeeded()
        }
    }

    private func hostApplyFlight(shooter: ArcherySide, outcome: ArcheryOutcome) {
        guard let s = state else { return }
        let next = ArcheryRules.applyingShot(to: s, shooter: shooter, hit: isHit(outcome), isBluetooth: true)
        isFlying = false
        updateState(next, broadcast: true)
        if next.phase == .roundOver {
            scheduleNextRound(from: next)
        }
    }

    private func scheduleNextRound(from state: ArcheryMatchState) {
        nextRoundWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, let cur = self.state,
                  cur.phase == .roundOver, self.isHostSide else { return }
            let nextRound = cur.roundIndex + 1
            let obstacles = ArcheryObstacleFactory.generate(seed: cur.seed, round: nextRound, difficulty: nil)
            let next = ArcheryRules.nextRound(from: cur, obstacles: obstacles)
            self.resetAllTransient()
            self.updateState(next, broadcast: true)
        }
        nextRoundWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
    }

    private func isHit(_ outcome: ArcheryOutcome) -> Bool {
        if case .hitTarget = outcome { return true }
        return false
    }

    // MARK: - 弹道动画

    private func startFlight(shot: ArcheryShot, shooter: ArcherySide,
                             completion: @escaping (ArcheryOutcome) -> Void) {
        flightTimer?.invalidate()
        let obstacles = state?.obstacles ?? []
        let sim = ArcheryEngine.simulate(shot: shot, shooter: shooter, obstacles: obstacles)
        flightPath = sim.path
        flightDuration = max(sim.duration, 0.16)
        flightStart = Date()
        arrowAngle = atan2(shot.vy, shot.vx)
        arrowPosition = sim.path.first

        flightTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            let start = self.flightStart ?? Date()
            let elapsed = Date().timeIntervalSince(start)
            let ratio = min(1.0, max(0.0, elapsed / self.flightDuration))
            let lastIndex = max(0, self.flightPath.count - 1)
            let idx = min(lastIndex, Int((Double(lastIndex) * ratio).rounded()))
            if self.flightPath.indices.contains(idx) {
                self.arrowPosition = self.flightPath[idx]
            }
            let vyNow = shot.vy + ArcheryArena.gravity * elapsed
            self.arrowAngle = atan2(vyNow, shot.vx)

            if ratio >= 1.0 {
                timer.invalidate()
                self.flightTimer = nil
                self.arrowPosition = nil
                if case .hitTarget(let point) = sim.outcome {
                    self.hitMarker = point
                    self.hitSide = shooter.opposite
                }
                self.isFlying = false
                completion(sim.outcome)
            }
        }
    }

    // MARK: - 单人 AI

    private func scheduleAIShotIfNeeded() {
        guard case .single(let difficulty) = mode,
              let s = state, s.phase == .aiming, s.turn == .guest, !isFlying else { return }
        let token = UUID()
        aiToken = token
        let obstacles = s.obstacles
        let seed = Int.random(in: 1...1_000_000)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self = self, self.aiToken == token else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let shot = ArcheryAI.chooseShot(shooter: .guest, obstacles: obstacles,
                                                difficulty: difficulty, seed: seed)
                DispatchQueue.main.async {
                    guard self.aiToken == token,
                          let cur = self.state,
                          cur.phase == .aiming, cur.turn == .guest,
                          !self.isFlying, !self.showResult else { return }
                    self.fireShot(shot, shooter: .guest)
                }
            }
        }
    }

    // MARK: - 再来一局 / 返回

    var rematchTitle: String {
        if isSingle { return "再来一局" }
        return isHostSide ? "再来一局" : "请求再来一局"
    }

    var canRematch: Bool {
        if isSingle { return true }
        return isHostSide || !awaitingSync
    }

    func rematch() {
        switch mode {
        case .single(let difficulty):
            startSingle(difficulty: difficulty)
        case .bluetooth:
            if isHostSide {
                beginHostMatch()
            } else {
                awaitingSync = true
                showToast("已请求再来一局，等待主机开始")
                bt.send(.archeryRematchRequest)
            }
        }
    }

    func leaveToMenu() {
        flightTimer?.invalidate()
        flightTimer = nil
        readyTimer?.invalidate()
        readyTimer = nil
        nextRoundWorkItem?.cancel()
        nextRoundWorkItem = nil
        toastWorkItem?.cancel()
        toastWorkItem = nil
        if case .bluetooth = mode {
            bt.onMessage = nil
            bt.onConnected = nil
            bt.onDisconnected = nil
            bt.onConnectFailed = nil
            bt.disconnect()
        }
    }

    // MARK: - 界面派生状态

    var hostHP: Int { state?.hostHP ?? 0 }
    var guestHP: Int { state?.guestHP ?? 0 }
    var myHP: Int { mySide == .host ? hostHP : guestHP }
    var opponentHP: Int { mySide == .host ? guestHP : hostHP }

    var myRoundsWon: Int {
        guard let s = state else { return 0 }
        return mySide == .host ? s.hostRoundsWon : s.guestRoundsWon
    }

    var opponentRoundsWon: Int {
        guard let s = state else { return 0 }
        return mySide == .host ? s.guestRoundsWon : s.hostRoundsWon
    }

    var modeTitle: String {
        switch mode {
        case .single(let d): return "单机 · \(d.displayName)"
        case .bluetooth: return "蓝牙对战"
        }
    }

    var progressText: String {
        guard let s = state else { return "等待开始" }
        if isSingle {
            return "\(difficulty?.displayName ?? "") · 3 血对决"
        }
        let roundText = s.roundIndex > ArcheryRules.regularRounds
            ? "加赛第 \(s.roundIndex - ArcheryRules.regularRounds) 局"
            : "第 \(min(s.roundIndex, ArcheryRules.regularRounds))/\(ArcheryRules.regularRounds) 局"
        return "\(roundText) · 局分 \(myRoundsWon)-\(opponentRoundsWon)"
    }

    /// 本局先射方提示：第 1 局左侧（主机）先射，之后每局轮换
    var firstShotHint: String {
        guard let s = state, s.phase == .aiming else { return "" }
        let first: ArcherySide = s.roundIndex % 2 == 1 ? .host : .guest
        return first == mySide ? "本局你先射" : "本局对手先射"
    }

    var phaseHint: String {
        if waitingStart { return "等待对手进入对局…" }
        if disconnected { return "连接已断开" }
        guard let s = state else { return "" }
        if s.phase == .roundOver { return "" }
        if s.phase == .finished { return "" }
        if s.turn == mySide {
            if isFlying { return "箭在飞…" }
            return "按住并向后拖动拉弓，松手发射"
        }
        return isSingle ? "对手正在瞄准…" : "等待对方射箭…"
    }

    /// 每局结束的短暂横幅
    var roundBannerText: String? {
        guard let s = state, s.phase == .roundOver else { return nil }
        let roundWinner: ArcherySide = s.hostHP == 0 ? .guest : .host
        return roundWinner == mySide ? "本局你赢了！" : "对方赢了本局"
    }

    var roundBannerSubtitle: String? {
        guard let s = state, s.phase == .roundOver else { return nil }
        if s.roundIndex >= ArcheryRules.regularRounds && s.hostRoundsWon == s.guestRoundsWon {
            return "第 \(s.roundIndex) 局结束 · 5:5 进入加赛"
        }
        return "第 \(s.roundIndex) 局结束"
    }

    var resultTitle: String {
        guard let s = state, let winner = s.winner else { return "对局结束" }
        return winner == mySide ? "你赢了！" : "对方获胜"
    }

    var resultSubtitle: String {
        guard let s = state else { return "" }
        if isSingle {
            return "你剩 \(max(0, hostHP)) 血 · 对方剩 \(max(0, guestHP)) 血"
        }
        let base = "大局比分 你 \(myRoundsWon) : \(opponentRoundsWon) 对方"
        if s.roundIndex > ArcheryRules.regularRounds {
            return base + " · 加赛第 \(s.roundIndex - ArcheryRules.regularRounds) 局胜出"
        }
        return base
    }

    func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.toast = nil
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
    }
}
