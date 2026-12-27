import Foundation

/// 21 点规则引擎：6 副牌、软 17 停牌、黑杰克 1.5 倍、两人轮流坐庄对赌
enum BlackjackEngine {
    static let startingChips = 10000
    static let minStake = 100
    static let maxStake = 1000
    static let deckCount = 6
    /// 庄家拿到软 17 时停牌（对玩家更友好，也是常见规则）
    static let standOnSoft17 = true

    struct HandTotal {
        let total: Int
        let isSoft: Bool
        let isBust: Bool
    }

    /// A 算 1 或 11（自动取不爆牌的最大值），J/Q/K 算 10
    static func handTotal(_ hand: [BlackjackCard]) -> HandTotal {
        var total = 0
        var aces = 0
        for card in hand {
            if card.rank == 1 {
                aces += 1
                total += 1
            } else {
                total += min(card.rank, 10)
            }
        }
        let isSoft = aces > 0 && total + 10 <= 21
        if isSoft { total += 10 }
        return HandTotal(total: total, isSoft: isSoft, isBust: total > 21)
    }

    static func isBlackjack(_ hand: [BlackjackCard]) -> Bool {
        hand.count == 2 && handTotal(hand).total == 21
    }

    /// 生成并洗匀 6 副牌（312 张）
    static func makeShoe<R: RandomNumberGenerator>(using rng: inout R) -> [BlackjackCard] {
        var cards: [BlackjackCard] = []
        cards.reserveCapacity(52 * deckCount)
        for _ in 0..<deckCount {
            for suit in BlackjackSuit.allCases {
                for rank in 1...13 {
                    cards.append(BlackjackCard(rank: rank, suit: suit))
                }
            }
        }
        for i in stride(from: cards.count - 1, through: 1, by: -1) {
            let j = Int.random(in: 0...i, using: &rng)
            cards.swapAt(i, j)
        }
        return cards
    }

    /// 剩余不足 1/4 时重洗，避免算牌并防止牌靴抽空
    static func ensureShoe<R: RandomNumberGenerator>(_ shoe: inout [BlackjackCard],
                                                    using rng: inout R) {
        if shoe.count < (52 * deckCount) / 4 {
            shoe = makeShoe(using: &rng)
        }
    }

    static func draw<R: RandomNumberGenerator>(from shoe: inout [BlackjackCard],
                                              using rng: inout R) -> BlackjackCard {
        ensureShoe(&shoe, using: &rng)
        return shoe.removeLast()
    }

    /// 给坐庄方的建议（软 17 建议停牌，但手动模式下仍可继续要牌）
    static func bankerShouldHit(_ hand: [BlackjackCard]) -> Bool {
        let t = handTotal(hand)
        if t.total < 17 { return true }
        if standOnSoft17 && t.total == 17 && t.isSoft { return false }
        return false
    }

    /// 本机起手：10000 本金；蓝牙首局主机坐庄，单机 AI 坐庄
    static func newMatch(isSingle: Bool) -> BlackjackMatchState {
        BlackjackMatchState(roundIndex: 1, phase: .betting,
                            dealer: isSingle ? .guest : .host,
                            stake: minStake,
                            hostChips: startingChips, guestChips: startingChips,
                            playerHand: [], bankerHand: [], outcome: nil,
                            holeHidden: false, lastAction: nil, isSingle: isSingle)
    }

    static func canBet(_ stake: Int, state: BlackjackMatchState) -> Bool {
        guard stake >= minStake, stake <= maxStake else { return false }
        if state.chips(for: .host) < stake { return false }
        if !state.isSingle && state.chips(for: .guest) < stake { return false }
        return true
    }

    /// 闲家发两张、庄家发两张；任一方起手黑杰克则直接结算
    static func deal<R: RandomNumberGenerator>(_ state: BlackjackMatchState,
                                               shoe: inout [BlackjackCard],
                                               using rng: inout R) -> BlackjackMatchState {
        var s = state
        guard s.phase == .betting, canBet(s.stake, state: s) else { return s }
        s.playerHand = [draw(from: &shoe, using: &rng), draw(from: &shoe, using: &rng)]
        s.bankerHand = [draw(from: &shoe, using: &rng), draw(from: &shoe, using: &rng)]
        if isBlackjack(s.playerHand) || isBlackjack(s.bankerHand) {
            s.holeHidden = false
            s.outcome = settle(playerHand: s.playerHand, bankerHand: s.bankerHand,
                               stake: s.stake, dealer: s.dealer)
            s.phase = .settled
            return applyOutcome(s)
        }
        s.holeHidden = true
        s.lastAction = nil
        s.phase = .playerTurn
        return s
    }

    /// 闲家要牌；爆牌则立即判负（庄家不必补牌），达到 21 点则进入庄家回合
    static func hit<R: RandomNumberGenerator>(_ state: BlackjackMatchState,
                                              shoe: inout [BlackjackCard],
                                              using rng: inout R) -> BlackjackMatchState {
        var s = state
        guard s.phase == .playerTurn else { return s }
        s.playerHand.append(draw(from: &shoe, using: &rng))
        s.lastAction = .playerHit
        let t = handTotal(s.playerHand)
        if t.isBust {
            s.holeHidden = false
            s.outcome = settle(playerHand: s.playerHand, bankerHand: s.bankerHand,
                               stake: s.stake, dealer: s.dealer)
            s.phase = .settled
            return applyOutcome(s)
        }
        if t.total == 21 {
            return beginBankerTurn(s)
        }
        return s
    }

    /// 闲家停牌；翻开庄家暗牌，交由坐庄方手动逐张要牌 / 停牌
    static func stand(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        guard s.phase == .playerTurn else { return s }
        s.lastAction = .playerStand
        return beginBankerTurn(s)
    }

    /// 进入庄家回合：翻牌并等待坐庄方手动操作
    private static func beginBankerTurn(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        s.holeHidden = false
        s.lastAction = .revealHole
        s.phase = .bankerTurn
        return s
    }

    /// 庄家手动要牌一张；爆牌立即结算，否则停留在庄家回合继续由坐庄方决定
    static func bankerHit<R: RandomNumberGenerator>(_ state: BlackjackMatchState,
                                                    shoe: inout [BlackjackCard],
                                                    using rng: inout R) -> BlackjackMatchState {
        var s = state
        guard s.phase == .bankerTurn else { return s }
        s.bankerHand.append(draw(from: &shoe, using: &rng))
        s.lastAction = .bankerHit
        if handTotal(s.bankerHand).isBust {
            return settleBanker(s)
        }
        return s
    }

    /// 庄家手动停牌，立即结算
    static func bankerStand(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        guard s.phase == .bankerTurn else { return s }
        s.lastAction = .bankerStand
        return settleBanker(s)
    }

    private static func settleBanker(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        s.holeHidden = false
        s.outcome = settle(playerHand: s.playerHand, bankerHand: s.bankerHand,
                           stake: s.stake, dealer: s.dealer)
        s.phase = .settled
        return applyOutcome(s)
    }

    /// 结算：黑杰克赔 1.5 倍，普通胜负赔 1 倍，平局退注
    static func settle(playerHand: [BlackjackCard], bankerHand: [BlackjackCard],
                       stake: Int, dealer: BlackjackSeat) -> BlackjackOutcome {
        let player = handTotal(playerHand)
        let banker = handTotal(bankerHand)
        let playerBJ = isBlackjack(playerHand)
        let bankerBJ = isBlackjack(bankerHand)
        let playerSeat = dealer.opponent
        let blackjackPay = stake + stake / 2

        if playerBJ && bankerBJ {
            return BlackjackOutcome(winner: nil, amount: 0,
                                    playerTotal: 21, bankerTotal: 21, reason: "双方黑杰克，平局")
        }
        if playerBJ {
            return BlackjackOutcome(winner: playerSeat, amount: blackjackPay,
                                    playerTotal: 21, bankerTotal: banker.total, reason: "闲家黑杰克")
        }
        if bankerBJ {
            return BlackjackOutcome(winner: dealer, amount: blackjackPay,
                                    playerTotal: player.total, bankerTotal: 21, reason: "庄家黑杰克")
        }
        if player.isBust {
            return BlackjackOutcome(winner: dealer, amount: stake,
                                    playerTotal: player.total, bankerTotal: banker.total, reason: "闲家爆牌")
        }
        if banker.isBust {
            return BlackjackOutcome(winner: playerSeat, amount: stake,
                                    playerTotal: player.total, bankerTotal: banker.total, reason: "庄家爆牌")
        }
        if player.total > banker.total {
            return BlackjackOutcome(winner: playerSeat, amount: stake,
                                    playerTotal: player.total, bankerTotal: banker.total, reason: "闲家点数更大")
        }
        if banker.total > player.total {
            return BlackjackOutcome(winner: dealer, amount: stake,
                                    playerTotal: player.total, bankerTotal: banker.total, reason: "庄家点数更大")
        }
        return BlackjackOutcome(winner: nil, amount: 0,
                                playerTotal: player.total, bankerTotal: banker.total, reason: "点数相同，平局")
    }

    static func applyOutcome(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        guard var outcome = s.outcome, let winner = outcome.winner else { return s }
        // 对赌时输家最多付清自己剩余本金，避免出现负本金
        let paid = min(outcome.amount, state.chips(for: winner.opponent))
        if paid != outcome.amount {
            outcome = BlackjackOutcome(winner: outcome.winner, amount: paid,
                                       playerTotal: outcome.playerTotal,
                                       bankerTotal: outcome.bankerTotal,
                                       reason: outcome.reason)
            s.outcome = outcome
        }
        s.hostChips += (winner == .host ? paid : -paid)
        s.guestChips += (winner == .guest ? paid : -paid)
        return s
    }

    /// 进入下一局：蓝牙每局交换坐庄方，单机固定 AI 坐庄
    static func nextRound(_ state: BlackjackMatchState) -> BlackjackMatchState {
        var s = state
        s.roundIndex += 1
        if !s.isSingle { s.dealer = s.dealer.opponent }
        if s.isSingle && s.guestChips < startingChips { s.guestChips = startingChips }
        s.phase = .betting
        s.stake = minStake
        s.playerHand = []
        s.bankerHand = []
        s.outcome = nil
        s.holeHidden = false
        s.lastAction = nil
        return s
    }
}
