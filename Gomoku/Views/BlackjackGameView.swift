import SwiftUI

/// 21 点对局界面：10000 本金、单局 100~1000、蓝牙轮流坐庄对赌
struct BlackjackGameView: View {
    @StateObject var vm: BlackjackGameViewModel
    let onBackToMenu: () -> Void

    init(mode: BlackjackGameMode, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: BlackjackGameViewModel(mode: mode))
        self.onBackToMenu = onBackToMenu
    }

    private var myHand: [BlackjackCard] { vm.state.hand(for: vm.mySeat) }
    private var opponentHand: [BlackjackCard] { vm.state.hand(for: vm.mySeat.opponent) }
    private var opponentMask: BlackjackHandMask { vm.handMask(for: vm.mySeat.opponent) }
    private var myMask: BlackjackHandMask { vm.handMask(for: vm.mySeat) }
    private var isBluetooth: Bool { !vm.state.isSingle }

    var body: some View {
        VStack(spacing: 12) {
            header

            chipsBar

            Spacer(minLength: 4)

            VStack(spacing: 14) {
                handSection(title: opponentTitle, hand: opponentHand, mask: opponentMask,
                            badge: opponentIsBanker ? bankerBadge : playerBadge)
                Divider().overlay(Color.white.opacity(0.18))
                handSection(title: myTitle, hand: myHand, mask: myMask,
                            badge: opponentIsBanker ? playerBadge : bankerBadge)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Color(red: 0.10, green: 0.36, blue: 0.26),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1))
            .padding(.horizontal, 12)

            if let outcome = vm.state.outcome, vm.state.phase == .settled {
                settlementBanner(outcome)
                    .padding(.horizontal, 12)
            }

            Spacer(minLength: 4)

            actionArea
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.08, green: 0.26, blue: 0.19),
                                    Color(red: 0.12, green: 0.34, blue: 0.24)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .foregroundColor(.white)
        .overlay {
            if vm.disconnected || vm.reconnecting { disconnectedOverlay }
        }
        .overlay(alignment: .top) {
            if let toast = vm.toast {
                Text(toast)
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.78), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: vm.toast)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                vm.leaveToMenu()
                onBackToMenu()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("21点 · 第 \(vm.state.roundIndex) 局")
                    .font(.subheadline.bold())
                Text(isBluetooth ? "蓝牙轮流坐庄 · 庄家手动逐张" : "单机 · AI 庄家逐张演示")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            Text(vm.state.dealer == vm.mySeat ? "我方坐庄" : "我方闲家")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var chipsBar: some View {
        HStack(spacing: 10) {
            chipCard(title: "我方本金", value: vm.myChips, highlight: true)
            chipCard(title: isBluetooth ? "对方本金" : "庄家本金", value: vm.opponentChips, highlight: false)
            chipCard(title: "本局下注", value: vm.state.stake, highlight: false)
        }
        .padding(.horizontal, 12)
    }

    private func chipCard(title: String, value: Int, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
            Text("¥\(value)")
                .font(.system(.subheadline, design: .rounded).bold())
                .foregroundColor(highlight ? Color(red: 1.0, green: 0.84, blue: 0.42) : .white)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var opponentTitle: String {
        let role = vm.mySeat.opponent == vm.state.dealer ? "庄家" : "闲家"
        return isBluetooth ? "对方 · \(role)" : "AI · \(role)"
    }

    private var myTitle: String {
        "你 · \(vm.mySeat == vm.state.dealer ? "庄家" : "闲家")"
    }

    private var opponentIsBanker: Bool { vm.mySeat.opponent == vm.state.dealer }

    private var bankerBadge: String? {
        guard let action = vm.state.lastAction else { return nil }
        switch action {
        case .revealHole: return "亮牌"
        case .bankerHit: return "要牌"
        case .bankerStand: return "停牌"
        case .playerHit, .playerStand: return nil
        }
    }

    private var playerBadge: String? {
        guard let action = vm.state.lastAction else { return nil }
        switch action {
        case .playerHit: return "要牌"
        case .playerStand: return "停牌"
        case .revealHole, .bankerHit, .bankerStand: return nil
        }
    }

    private func handSection(title: String, hand: [BlackjackCard],
                             mask: BlackjackHandMask, badge: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.92))
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(red: 0.95, green: 0.72, blue: 0.28), in: Capsule())
                        .foregroundColor(.black)
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()
                if !hand.isEmpty {
                    switch mask {
                    case .none:
                        let t = BlackjackEngine.handTotal(hand)
                        Text("\(t.total) 点\(t.isSoft ? "（软）" : "")")
                            .font(.system(.subheadline, design: .rounded).bold())
                            .foregroundColor(t.isBust ? Color(red: 1.0, green: 0.45, blue: 0.40)
                                                      : Color(red: 1.0, green: 0.84, blue: 0.42))
                    case .holeCard:
                        let t = BlackjackEngine.handTotal(Array(hand.prefix(1)))
                        Text("\(t.total) + ?")
                            .font(.system(.subheadline, design: .rounded).bold())
                            .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.42))
                    case .allCards:
                        Text("点数未公开")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            if hand.isEmpty {
                Text("等待发牌…")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(hand.indices, id: \.self) { idx in
                            cardView(hand[idx], hidden: isCardHidden(idx, mask: mask))
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(.spring(response: 0.3, dampingFraction: 0.82), value: hand.count)
                }
            }
        }
        .animation(.easeInOut, value: badge)
    }

    private func isCardHidden(_ index: Int, mask: BlackjackHandMask) -> Bool {
        switch mask {
        case .none: return false
        case .holeCard: return index == 1
        case .allCards: return true
        }
    }

    private func cardView(_ card: BlackjackCard, hidden: Bool) -> some View {
        let red = card.suit.isRed
        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            if hidden {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.28, blue: 0.52))
                    .padding(4)
                    .overlay(
                        Text("21")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundColor(.white.opacity(0.8))
                    )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.label)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(red ? Color(red: 0.82, green: 0.14, blue: 0.14)
                                             : Color(red: 0.14, green: 0.14, blue: 0.16))
                    Text(card.suit.symbol)
                        .font(.system(size: 18))
                        .foregroundColor(red ? Color(red: 0.82, green: 0.14, blue: 0.14)
                                             : Color(red: 0.14, green: 0.14, blue: 0.16))
                }
                .padding(6)
                .frame(width: 50, height: 72, alignment: .topLeading)
            }
        }
        .frame(width: 50, height: 72)
        .animation(.easeInOut(duration: 0.25), value: hidden)
    }

    private func settlementBanner(_ outcome: BlackjackOutcome) -> some View {
        let isWin = outcome.winner == vm.mySeat
        let isPush = outcome.winner == nil
        let title = isPush ? "平局 · 退回本金" : (isWin ? "你赢了 ¥\(outcome.amount)" : "你输了 ¥\(outcome.amount)")
        let color: Color = isPush ? Color.white.opacity(0.85)
            : (isWin ? Color(red: 1.0, green: 0.84, blue: 0.42) : Color(red: 1.0, green: 0.48, blue: 0.42))
        // 明确标出本局胜利方（我方/对方 + 庄家/闲家），单机直接标 AI 或你
        let winnerLabel: String = {
            guard let winner = outcome.winner else { return "平局 · 双方退回本金" }
            let isDealer = winner == vm.state.dealer
            if vm.state.isSingle {
                return isDealer ? "本局胜方：AI 庄家" : "本局胜方：你（闲家）"
            }
            let side = winner == vm.mySeat ? "我方" : "对方"
            return "本局胜方：\(side) · \(isDealer ? "庄家" : "闲家")"
        }()
        return VStack(spacing: 5) {
            Text(winnerLabel)
                .font(.caption.weight(.bold))
                .foregroundColor(isPush ? .white.opacity(0.85)
                                        : Color(red: 1.0, green: 0.84, blue: 0.42))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background((isPush ? Color.white.opacity(0.14)
                                    : Color(red: 0.95, green: 0.72, blue: 0.28)), in: Capsule())
            Text(title)
                .font(.headline.bold())
                .foregroundColor(color)
            Text(outcome.reason)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var actionArea: some View {
        if !vm.canAffordMinStake {
            VStack(spacing: 10) {
                Text("本金不足 ¥\(BlackjackEngine.minStake)，无法继续下注")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                Button { vm.resetChips() } label: {
                    Text("重置本金 ¥\(BlackjackEngine.startingChips)")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Color(red: 0.95, green: 0.72, blue: 0.28))
            }
        } else {
            switch vm.state.phase {
            case .betting:
                if vm.isMyTurnToBet {
                    VStack(spacing: 10) {
                        HStack {
                            Text("选择下注")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("¥\(vm.state.stake)")
                                .font(.system(.headline, design: .rounded).bold())
                                .foregroundColor(Color(red: 1.0, green: 0.84, blue: 0.42))
                        }
                        Slider(value: Binding(
                            get: { Double(vm.state.stake) },
                            set: { vm.setStake(Int($0.rounded())) }
                        ), in: Double(BlackjackEngine.minStake)...Double(max(BlackjackEngine.minStake, vm.maxStakeForMe)),
                           step: 100)
                        HStack(spacing: 8) {
                            ForEach([100, 300, 500, 1000], id: \.self) { amount in
                                Button("¥\(amount)") { vm.setStake(amount) }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(vm.state.stake == amount
                                                ? Color(red: 0.95, green: 0.72, blue: 0.28)
                                                : Color.white.opacity(0.14),
                                                in: Capsule())
                                    .foregroundColor(vm.state.stake == amount ? .black : .white)
                                    .disabled(amount > vm.maxStakeForMe)
                                    .buttonStyle(.plain)
                            }
                        }
                        Button { vm.confirmBet() } label: {
                            Text("确认下注并发牌")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(Color(red: 0.95, green: 0.72, blue: 0.28))
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Text(isBluetooth ? "等待对方下注…" : "等待发牌…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            case .playerTurn, .bankerTurn:
                if vm.isMyTurnToAct {
                    VStack(spacing: 10) {
                        if vm.isBankerTurn {
                            let total = BlackjackEngine.handTotal(vm.state.bankerHand).total
                            let advice = BlackjackEngine.bankerShouldHit(vm.state.bankerHand)
                                ? "庄家 \(total) 点，建议继续要牌"
                                : "庄家 \(total) 点，建议停牌（软 17 也可继续要牌）"
                            Text(advice)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.78))
                                .frame(maxWidth: .infinity)
                        }
                        HStack(spacing: 12) {
                            Button { vm.hit() } label: {
                                Label("要牌", systemImage: "plus.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .tint(Color(red: 0.95, green: 0.72, blue: 0.28))
                            Button { vm.stand() } label: {
                                Label("停牌", systemImage: "hand.raised")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                    }
                } else {
                    let waiting: String
                    if vm.isAutomatedBankerTurn {
                        waiting = "庄家思考中…"
                    } else if vm.isBankerTurn {
                        waiting = isBluetooth ? "等待庄家要牌 / 停牌…" : "等待庄家行动…"
                    } else {
                        waiting = isBluetooth ? "等待对方行动…" : "等待发牌…"
                    }
                    Text(waiting)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            case .settled:
                VStack(spacing: 10) {
                    Button { vm.nextRound() } label: {
                        Text("下一局（换坐庄）")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Color(red: 0.95, green: 0.72, blue: 0.28))
                    if isBluetooth {
                        Button { vm.resetChips() } label: {
                            Text("重置我的本金为 ¥\(BlackjackEngine.startingChips)")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        }
    }

    private var disconnectedOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 16) {
                if vm.reconnecting {
                    ProgressView().scaleEffect(1.4)
                    Text("正在重连…").font(.title2.bold())
                    Text("请在两台设备上都点「重新连接」，连上后继续当前对局")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                    Button("取消") { vm.cancelReconnect() }.buttonStyle(.bordered)
                } else {
                    Image(systemName: "wifi.slash").font(.system(size: 44))
                    Text("连接已断开").font(.title2.bold())
                    Text("对手掉线或信号不稳定，可重新连接继续对局")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("返回主页") { vm.leaveToMenu(); onBackToMenu() }
                            .buttonStyle(.bordered)
                        Button("重新连接") { vm.reconnect() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .padding(40)
        }
        .foregroundColor(.primary)
    }
}
