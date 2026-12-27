import Foundation
import SwiftUI

/// 21 点对局状态机：10000 本金、单局 100~1000、蓝牙两人轮流坐庄对赌（主机权威发牌结算）
final class BlackjackGameViewModel: ObservableObject {
    @Published var state: BlackjackMatchState
    @Published var toast: String?
    @Published var disconnected = false
    @Published var reconnecting = false

    private var shoe: [BlackjackCard]
    private var rng = SystemRandomNumberGenerator()
    private var readyTimer: Timer?
    private var bankerTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var matchStarted = false
    private let bt = BluetoothService.shared

    var mySeat: BlackjackSeat { state.isSingle ? .host : (bt.isHost ? .host : .guest) }
    var myChips: Int { state.chips(for: mySeat) }
    var opponentChips: Int { state.chips(for: mySeat.opponent) }
    var isMyTurnToBet: Bool { state.phase == .betting && state.playerSeat == mySeat }
    var isMyTurnToAct: Bool {
        switch state.phase {
        case .playerTurn: return state.playerSeat == mySeat
        case .bankerTurn: return state.dealer == mySeat
        default: return false
        }
    }
    var isBankerTurn: Bool { state.phase == .bankerTurn }
    /// 单机时 AI 坐庄自动决策；蓝牙时由坐庄方手动决定
    var isAutomatedBankerTurn: Bool { state.phase == .bankerTurn && state.isSingle }
    /// 从本机视角看某一席位的牌面可见程度
    func handMask(for seat: BlackjackSeat) -> BlackjackHandMask {
        state.handMask(for: seat, viewer: mySeat)
    }
    var canAffordMinStake: Bool { myChips >= BlackjackEngine.minStake }
    var maxStakeForMe: Int {
        let cap = state.isSingle
            ? myChips
            : min(myChips, opponentChips)
        return min(BlackjackEngine.maxStake, max(BlackjackEngine.minStake, cap))
    }

    init(mode: BlackjackGameMode) {
        let isSingle = (mode == .single)
        self.state = BlackjackEngine.newMatch(isSingle: isSingle)
        var seedRng = SystemRandomNumberGenerator()
        self.shoe = BlackjackEngine.makeShoe(using: &seedRng)
        bindBluetooth()
        if !isSingle && !bt.isHost {
            startReadyLoop()
        }
    }

    deinit {
        readyTimer?.invalidate()
        bankerTimer?.invalidate()
        toastWorkItem?.cancel()
        // 蓝牙会话由 leaveToMenu 负责断开，避免临时实例销毁误切连接
    }

    // MARK: - 蓝牙绑定

    private func bindBluetooth() {
        guard !state.isSingle else { return }
        bt.bind(owner: self,
                message: { [weak self] in self?.handle($0) },
                connected: { [weak self] in
                    guard let self = self else { return }
                    self.disconnected = false
                    self.reconnecting = false
                    guard self.bt.isHost else { return }
                    // 重连成功：主机重新下发当前权威状态
                    self.broadcastState()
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
        if bt.isConnected { bt.send(.bjReady) }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] timer in
            guard let self = self, !self.matchStarted, !self.bt.isHost else {
                timer.invalidate()
                return
            }
            if self.bt.isConnected { self.bt.send(.bjReady) }
        }
        readyTimer = timer
    }

    private func markStarted() {
        matchStarted = true
        readyTimer?.invalidate()
        readyTimer = nil
    }

    private func handle(_ message: GameMessage) {
        switch message {
        case .bjReady:
            guard bt.isHost else { return }
            matchStarted = true
            broadcastState()
        case .bjState(let newState):
            markStarted()
            guard !bt.isHost else { return }
            state = newState
        case .bjAction(let seat, let action):
            guard bt.isHost else { return }
            apply(action: action, from: seat)
        case .bjRematchRequest:
            guard bt.isHost else { return }
            apply(action: .nextRound, from: .guest)
        default:
            break
        }
    }

    private func broadcastState() {
        guard !state.isSingle, bt.isConnected, bt.isHost else { return }
        bt.send(.bjState(state))
    }

    // MARK: - 操作入口

    func setStake(_ value: Int) {
        guard isMyTurnToBet else { return }
        let clamped = min(max(value, BlackjackEngine.minStake), BlackjackEngine.maxStake)
        state.stake = clamped
    }

    func confirmBet() {
        guard isMyTurnToBet else { return }
        dispatch(.bet(state.stake))
    }

    func hit() {
        guard isMyTurnToAct else { return }
        dispatch(.hit)
    }

    func stand() {
        guard isMyTurnToAct else { return }
        dispatch(.stand)
    }

    func nextRound() {
        guard state.phase == .settled else { return }
        dispatch(.nextRound)
    }

    func resetChips() {
        dispatch(.resetChips)
    }

    private func dispatch(_ action: BlackjackAction) {
        if state.isSingle || bt.isHost {
            apply(action: action, from: mySeat)
        } else if bt.isConnected {
            bt.send(.bjAction(seat: mySeat, action: action))
        }
    }

    /// 主机权威执行操作；单机时本机即主机
    private func apply(action: BlackjackAction, from seat: BlackjackSeat) {
        switch action {
        case .bet(let stake):
            guard state.phase == .betting, state.playerSeat == seat else { return }
            guard BlackjackEngine.canBet(stake, state: state) else {
                if seat == mySeat { showToast("下注需 100~1000 且不超过双方本金") }
                return
            }
            state.stake = stake
            state = BlackjackEngine.deal(state, shoe: &shoe, using: &rng)
        case .hit:
            switch state.phase {
            case .playerTurn where state.playerSeat == seat:
                state = BlackjackEngine.hit(state, shoe: &shoe, using: &rng)
            case .bankerTurn where state.dealer == seat:
                state = BlackjackEngine.bankerHit(state, shoe: &shoe, using: &rng)
            default:
                return
            }
        case .stand:
            switch state.phase {
            case .playerTurn where state.playerSeat == seat:
                state = BlackjackEngine.stand(state)
            case .bankerTurn where state.dealer == seat:
                state = BlackjackEngine.bankerStand(state)
            default:
                return
            }
        case .nextRound:
            guard state.phase == .settled else { return }
            state = BlackjackEngine.nextRound(state)
        case .resetChips:
            if seat == .host {
                state.hostChips = BlackjackEngine.startingChips
            } else {
                state.guestChips = BlackjackEngine.startingChips
            }
        }
        broadcastState()
        scheduleSingleBankerStep()
    }

    /// 单机模式 AI 坐庄：按软 17 建议逐张演示要牌 / 停牌，让节奏与蓝牙一致
    private func scheduleSingleBankerStep() {
        bankerTimer?.invalidate()
        bankerTimer = nil
        guard state.isSingle, state.phase == .bankerTurn else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in
            guard let self = self, self.state.isSingle, self.state.phase == .bankerTurn else { return }
            let action: BlackjackAction = BlackjackEngine.bankerShouldHit(self.state.bankerHand) ? .hit : .stand
            self.apply(action: action, from: self.state.dealer)
        }
        bankerTimer = timer
    }

    // MARK: - 断线重连与退出

    func reconnect() {
        guard !state.isSingle else { return }
        reconnecting = true
        disconnected = false
        if bt.isHost { bt.reconnectAsHost() } else { bt.reconnectAsGuest() }
    }

    func cancelReconnect() {
        bt.disconnect(source: "取消重连-21点")
        reconnecting = false
        disconnected = true
    }

    func leaveToMenu() {
        readyTimer?.invalidate()
        readyTimer = nil
        bankerTimer?.invalidate()
        bankerTimer = nil
        toastWorkItem?.cancel()
        toastWorkItem = nil
        if !state.isSingle {
            bt.unbind(owner: self)
            bt.disconnect(source: "离开对局-21点")
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: item)
    }
}
