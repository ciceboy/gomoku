import XCTest
@testable import Gomoku

final class BlackjackTests: XCTestCase {

    private func card(_ rank: Int, _ suit: BlackjackSuit = .spades) -> BlackjackCard {
        BlackjackCard(rank: rank, suit: suit)
    }

    func testStartingChipsAndStakeRange() {
        let s = BlackjackEngine.newMatch(isSingle: true)
        XCTAssertEqual(s.hostChips, 10000)
        XCTAssertEqual(s.guestChips, 10000)
        XCTAssertEqual(s.stake, 100)
        XCTAssertEqual(s.phase, .betting)
        XCTAssertEqual(s.dealer, .guest)
        XCTAssertTrue(s.isSingle)
        XCTAssertEqual(BlackjackEngine.minStake, 100)
        XCTAssertEqual(BlackjackEngine.maxStake, 1000)
        XCTAssertFalse(BlackjackEngine.canBet(99, state: s))
        XCTAssertFalse(BlackjackEngine.canBet(1001, state: s))
        XCTAssertTrue(BlackjackEngine.canBet(100, state: s))
        XCTAssertTrue(BlackjackEngine.canBet(1000, state: s))
    }

    func testHandTotalAceSoftAndHardAndBust() {
        XCTAssertEqual(BlackjackEngine.handTotal([card(1), card(7)]).total, 18)
        XCTAssertTrue(BlackjackEngine.handTotal([card(1), card(7)]).isSoft)
        XCTAssertEqual(BlackjackEngine.handTotal([card(1), card(9), card(5)]).total, 15)
        XCTAssertFalse(BlackjackEngine.handTotal([card(1), card(9), card(5)]).isSoft)
        XCTAssertEqual(BlackjackEngine.handTotal([card(1), card(1), card(9)]).total, 21)
        XCTAssertEqual(BlackjackEngine.handTotal([card(13), card(12), card(11)]).total, 30)
        XCTAssertTrue(BlackjackEngine.handTotal([card(13), card(12), card(11)]).isBust)
    }

    func testStandOnSoft17() {
        let soft17 = [card(1), card(6)]
        let hard17 = [card(10), card(7)]
        let soft16 = [card(1), card(5)]
        XCTAssertEqual(BlackjackEngine.handTotal(soft17).total, 17)
        XCTAssertTrue(BlackjackEngine.handTotal(soft17).isSoft)
        XCTAssertFalse(BlackjackEngine.bankerShouldHit(soft17), "软 17 应停牌")
        XCTAssertFalse(BlackjackEngine.bankerShouldHit(hard17), "硬 17 应停牌")
        XCTAssertTrue(BlackjackEngine.bankerShouldHit(soft16), "16 点应继续要牌")
    }

    func testBlackjackPaysThreeToTwo() {
        let player = [card(1, .hearts), card(13, .spades)]
        let banker = [card(10), card(8)]
        let o = BlackjackEngine.settle(playerHand: player, bankerHand: banker,
                                       stake: 1000, dealer: .host)
        XCTAssertEqual(o.winner, .guest)
        XCTAssertEqual(o.amount, 1500)
        XCTAssertEqual(o.reason, "闲家黑杰克")

        let both = [card(1), card(12)]
        let push = BlackjackEngine.settle(playerHand: both, bankerHand: both,
                                          stake: 500, dealer: .host)
        XCTAssertNil(push.winner)
        XCTAssertEqual(push.amount, 0)
    }

    func testSettleWinLosePushAndBust() {
        let playerWin = BlackjackEngine.settle(playerHand: [card(10), card(9)],
                                               bankerHand: [card(10), card(7)],
                                               stake: 300, dealer: .host)
        XCTAssertEqual(playerWin.winner, .guest)
        XCTAssertEqual(playerWin.amount, 300)

        let bankerWin = BlackjackEngine.settle(playerHand: [card(10), card(6)],
                                               bankerHand: [card(10), card(9)],
                                               stake: 300, dealer: .host)
        XCTAssertEqual(bankerWin.winner, .host)
        XCTAssertEqual(bankerWin.amount, 300)

        let push = BlackjackEngine.settle(playerHand: [card(10), card(8)],
                                          bankerHand: [card(9), card(9)],
                                          stake: 300, dealer: .host)
        XCTAssertNil(push.winner)
        XCTAssertEqual(push.amount, 0)

        let playerBust = BlackjackEngine.settle(playerHand: [card(10), card(9), card(5)],
                                                bankerHand: [card(10), card(7)],
                                                stake: 400, dealer: .guest)
        XCTAssertEqual(playerBust.winner, .guest)
        XCTAssertEqual(playerBust.amount, 400)
    }

    func testShoeHasSixDecksAndConservesCards() {
        var rng = SystemRandomNumberGenerator()
        let shoe = BlackjackEngine.makeShoe(using: &rng)
        XCTAssertEqual(shoe.count, 52 * BlackjackEngine.deckCount)
        var counts: [String: Int] = [:]
        for c in shoe { counts[c.id, default: 0] += 1 }
        XCTAssertEqual(counts.count, 52)
        XCTAssertTrue(counts.values.allSatisfy { $0 == BlackjackEngine.deckCount })
    }

    func testDealerAlternatesInBluetoothButNotSingle() {
        let single = BlackjackEngine.nextRound(BlackjackEngine.newMatch(isSingle: true))
        XCTAssertEqual(single.dealer, .guest)
        var bt = BlackjackEngine.newMatch(isSingle: false)
        XCTAssertEqual(bt.dealer, .host)
        bt = BlackjackEngine.nextRound(bt)
        XCTAssertEqual(bt.dealer, .guest)
        bt = BlackjackEngine.nextRound(bt)
        XCTAssertEqual(bt.dealer, .host)
    }

    /// 构造确定抽牌顺序的牌靴（draw 从末尾取牌；保留足够张数避免触发重洗）
    private func shoeWithTop(_ top: [BlackjackCard]) -> [BlackjackCard] {
        var rng = SystemRandomNumberGenerator()
        var shoe = BlackjackEngine.makeShoe(using: &rng)
        shoe.removeLast(top.count)
        shoe.append(contentsOf: top)
        return shoe
    }

    func testFullRoundConservesTotalChips() {
        var rng = SystemRandomNumberGenerator()
        var shoe = BlackjackEngine.makeShoe(using: &rng)
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.stake = 700
        s = BlackjackEngine.deal(s, shoe: &shoe, using: &rng)
        if s.phase == .playerTurn {
            s = BlackjackEngine.stand(s)
            XCTAssertEqual(s.phase, .bankerTurn)
            s = BlackjackEngine.bankerStand(s)
        }
        XCTAssertEqual(s.phase, .settled)
        XCTAssertNotNil(s.outcome)
        XCTAssertEqual(s.hostChips + s.guestChips, 20000, "两人本金总和应守恒")
    }

    func testBankerTurnIsManualAndStepwise() {
        var rng = SystemRandomNumberGenerator()
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.dealer = .host
        s.stake = 500
        s.phase = .playerTurn
        s.holeHidden = true
        s.playerHand = [card(10), card(8)]   // 闲家 18
        s.bankerHand = [card(10), card(5)]   // 庄家 15
        var shoe = shoeWithTop([card(4)])    // 庄家要一张 4 → 19

        s = BlackjackEngine.stand(s)
        XCTAssertEqual(s.phase, .bankerTurn)
        XCTAssertFalse(s.holeHidden, "进入庄家回合应翻开暗牌")
        XCTAssertEqual(s.lastAction, .revealHole)

        s = BlackjackEngine.bankerHit(s, shoe: &shoe, using: &rng)
        XCTAssertEqual(s.phase, .bankerTurn, "要牌后仍由坐庄方决定，不自动结算")
        XCTAssertEqual(s.bankerHand.count, 3)
        XCTAssertEqual(BlackjackEngine.handTotal(s.bankerHand).total, 19)
        XCTAssertEqual(s.lastAction, .bankerHit)

        s = BlackjackEngine.bankerStand(s)
        XCTAssertEqual(s.phase, .settled)
        XCTAssertEqual(s.lastAction, .bankerStand)
        XCTAssertEqual(s.outcome?.winner, .host)
        XCTAssertEqual(s.outcome?.amount, 500)
        XCTAssertEqual(s.hostChips + s.guestChips, 20000)
        XCTAssertEqual(BlackjackEngine.nextRound(s).lastAction, nil)
    }

    func testSoft17BankerCanContinueHitting() {
        var rng = SystemRandomNumberGenerator()
        var s = BlackjackEngine.newMatch(isSingle: true)
        s.phase = .bankerTurn
        s.playerHand = [card(10), card(9)]
        s.bankerHand = [card(1, .hearts), card(6, .spades)] // 软 17
        s.holeHidden = false
        var shoe = shoeWithTop([card(10)])
        XCTAssertEqual(BlackjackEngine.handTotal(s.bankerHand).total, 17)
        XCTAssertTrue(BlackjackEngine.handTotal(s.bankerHand).isSoft)

        s = BlackjackEngine.bankerHit(s, shoe: &shoe, using: &rng)
        XCTAssertEqual(s.bankerHand.count, 3, "软 17 手动模式下可继续要牌")
        XCTAssertEqual(s.phase, .bankerTurn, "不会因建议停牌而自动结算")
        XCTAssertEqual(s.lastAction, .bankerHit)
    }

    func testBankerBustSettlesImmediately() {
        var rng = SystemRandomNumberGenerator()
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.dealer = .host
        s.stake = 400
        s.phase = .bankerTurn
        s.playerHand = [card(10), card(9)]   // 19
        s.bankerHand = [card(10), card(10)]  // 20
        var shoe = shoeWithTop([card(5)])

        s = BlackjackEngine.bankerHit(s, shoe: &shoe, using: &rng)
        XCTAssertEqual(s.phase, .settled)
        XCTAssertEqual(s.outcome?.winner, .guest, "庄家爆牌，闲家胜")
        XCTAssertEqual(s.outcome?.amount, 400)
        XCTAssertEqual(s.hostChips + s.guestChips, 20000)
    }

    func testPlayerBustSkipsBankerTurn() {
        var rng = SystemRandomNumberGenerator()
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.dealer = .host
        s.stake = 300
        s.phase = .playerTurn
        s.holeHidden = true
        s.playerHand = [card(10), card(9)]
        s.bankerHand = [card(10), card(7)]
        var shoe = shoeWithTop([card(5)])

        s = BlackjackEngine.hit(s, shoe: &shoe, using: &rng)
        XCTAssertEqual(s.phase, .settled, "闲家爆牌立即结算，无需庄家行动")
        XCTAssertEqual(s.outcome?.winner, .host)
        XCTAssertFalse(s.holeHidden)
    }

    func testPhaseGuardsPreventOutOfTurnActions() {
        var rng = SystemRandomNumberGenerator()
        var shoe = shoeWithTop([card(4)])
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.phase = .playerTurn
        s.playerHand = [card(10), card(8)]
        s.bankerHand = [card(10), card(5)]
        XCTAssertEqual(BlackjackEngine.bankerHit(s, shoe: &shoe, using: &rng), s)
        XCTAssertEqual(BlackjackEngine.bankerStand(s), s)

        s.phase = .bankerTurn
        XCTAssertEqual(BlackjackEngine.hit(s, shoe: &shoe, using: &rng), s)
        XCTAssertEqual(BlackjackEngine.stand(s), s)
    }

    func testSettlementNeverMakesChipsNegative() {
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.hostChips = 300
        s.guestChips = 100
        s.stake = 100
        s.playerHand = [card(1, .hearts), card(13, .spades)]   // 闲家黑杰克
        s.bankerHand = [card(10), card(8)]
        s.dealer = .host
        s = BlackjackEngine.applyOutcome(s)
        XCTAssertEqual(s.hostChips, 0, "输家最多付清剩余本金")
        XCTAssertEqual(s.guestChips, 400)
        XCTAssertEqual(s.outcome?.amount, 300)
        XCTAssertEqual(s.hostChips + s.guestChips, 400)
    }

    func testHandVisibilityHidesPlayerFromBankerUntilSettled() {
        var s = BlackjackEngine.newMatch(isSingle: false)
        s.dealer = .host
        s.phase = .playerTurn
        s.holeHidden = true
        // 庄家视角：结算前看不到闲家任何点数
        XCTAssertEqual(s.handMask(for: .guest, viewer: .host), .allCards)
        XCTAssertEqual(s.handMask(for: .host, viewer: .host), .none)
        // 闲家视角：只能看到庄家第一张明牌
        XCTAssertEqual(s.handMask(for: .host, viewer: .guest), .holeCard)
        XCTAssertEqual(s.handMask(for: .guest, viewer: .guest), .none)

        s = BlackjackEngine.stand(s) // 进入庄家回合，翻开庄家暗牌
        XCTAssertEqual(s.phase, .bankerTurn)
        XCTAssertEqual(s.handMask(for: .guest, viewer: .host), .allCards, "庄家补牌期间仍看不到闲家点数")
        XCTAssertEqual(s.handMask(for: .host, viewer: .guest), .none, "闲家可观看庄家逐张补牌")

        s.phase = .settled
        XCTAssertEqual(s.handMask(for: .guest, viewer: .host), .none, "结算后一起亮牌")
        XCTAssertEqual(s.handMask(for: .host, viewer: .guest), .none)
    }

    func testSinglePlayerHandVisibilityFollowsSameRule() {
        var s = BlackjackEngine.newMatch(isSingle: true)
        s.phase = .playerTurn
        s.holeHidden = true
        // 单机玩家是闲家(.host)，AI 是庄家(.guest)
        XCTAssertEqual(s.handMask(for: .guest, viewer: .host), .holeCard)
        XCTAssertEqual(s.handMask(for: .host, viewer: .host), .none)
        XCTAssertEqual(s.handMask(for: .host, viewer: .guest), .allCards, "AI 坐庄同样不偷看玩家点数")
        s = BlackjackEngine.stand(s)
        XCTAssertEqual(s.handMask(for: .guest, viewer: .host), .none)
        XCTAssertEqual(s.handMask(for: .host, viewer: .guest), .allCards)
    }

    func testBlackjackMessageCodecAndLogName() {
        let state = BlackjackEngine.newMatch(isSingle: false)
        let messages: [GameMessage] = [
            .bjReady,
            .bjState(state),
            .bjAction(seat: .guest, action: .bet(500)),
            .bjAction(seat: .host, action: .hit),
            .bjRematchRequest
        ]
        for m in messages {
            guard let data = MessageCodec.encode(m) else { XCTFail("编码失败: \(m)"); continue }
            XCTAssertEqual(MessageCodec.decode(data), m)
        }
        XCTAssertEqual(GameMessage.bjReady.logName, "bjReady")
        XCTAssertEqual(GameMessage.bjState(state).logName, "bjState")
        XCTAssertEqual(GameKind.blackjack.serviceType, "blackjack-bt")
        XCTAssertEqual(GameKind.blackjack.bonjourService, "_blackjack-bt._tcp")
        XCTAssertNotEqual(GameKind.blackjack.serviceType, GameKind.archery.serviceType)
    }
}
