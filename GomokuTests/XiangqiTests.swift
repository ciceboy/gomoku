import XCTest
import SwiftUI
@testable import Gomoku

final class XiangqiTests: XCTestCase {

    func testInitialSetup() {
        let b = XiangqiBoard()
        XCTAssertEqual(b.currentTurn, .red)
        XCTAssertEqual(b.piece(at: 9, col: 4)?.type, .general)
        XCTAssertEqual(b.piece(at: 0, col: 4)?.type, .general)
        XCTAssertEqual(b.piece(at: 9, col: 4)?.side, .red)
        XCTAssertEqual(b.piece(at: 0, col: 4)?.side, .black)
        XCTAssertEqual(b.piece(at: 7, col: 1)?.type, .cannon)
        XCTAssertEqual(b.piece(at: 6, col: 0)?.type, .soldier)
        XCTAssertEqual(b.legalMoves(for: .red).count, 44, "中国象棋红方开局标准合法着法为 44 步")
    }

    func testHorseLegBlocked() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let horse = XiangqiPiece(type: .horse, side: .red)
        let blocker = XiangqiPiece(type: .soldier, side: .red)
        // 红马 (5,4)，若 (4,4) 有子蹩住上腿，则不能跳到 (3,3)/(3,5)
        let blocked = XiangqiBoard(pieces: [
            (9, 4, redG), (0, 4, blackG), (5, 4, horse), (4, 4, blocker)
        ])
        let moves = blocked.pseudoLegalMoves(from: XiangqiCoord(row: 5, col: 4))
        XCTAssertFalse(moves.contains { $0.toRow == 3 && ($0.toCol == 3 || $0.toCol == 5) },
                       "蹩马腿不能跳到 (3,3)/(3,5)")
        // 移开蹩腿子后可跳
        let free = XiangqiBoard(pieces: [
            (9, 4, redG), (0, 4, blackG), (5, 4, horse)
        ])
        let freeMoves = free.pseudoLegalMoves(from: XiangqiCoord(row: 5, col: 4))
        XCTAssertTrue(freeMoves.contains { $0.toRow == 3 && $0.toCol == 3 })
        XCTAssertTrue(freeMoves.contains { $0.toRow == 3 && $0.toCol == 5 })
    }

    func testCannonMustJumpToCapture() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let cannon = XiangqiPiece(type: .cannon, side: .red)
        let screen = XiangqiPiece(type: .soldier, side: .red)
        let target = XiangqiPiece(type: .chariot, side: .black)
        // 红炮 (5,4)，(5,5) 为炮架，(5,7) 为黑车：可隔炮架吃 (5,7)
        let b = XiangqiBoard(pieces: [
            (9, 4, redG), (0, 4, blackG), (5, 4, cannon), (5, 5, screen), (5, 7, target)
        ])
        let moves = b.pseudoLegalMoves(from: XiangqiCoord(row: 5, col: 4))
        XCTAssertTrue(moves.contains { $0.toRow == 5 && $0.toCol == 7 && $0.captured == target },
                      "炮应隔一个炮架吃黑车")
        // (5,6) 是炮架之后的空位，不能落子
        XCTAssertFalse(moves.contains { $0.toRow == 5 && $0.toCol == 6 })
        // 未越炮架前的空位 (5,3) 可走
        XCTAssertTrue(moves.contains { $0.toRow == 5 && $0.toCol == 3 })
    }

    func testGeneralCannotFaceEachOther() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        // 两将同列、中间无子 → 照面，双方均处于「被将军」状态
        let facing = XiangqiBoard(pieces: [(9, 4, redG), (0, 4, blackG)])
        XCTAssertTrue(facing.isInCheck(side: .red))
        XCTAssertTrue(facing.isInCheck(side: .black))
        // 中间隔一子 → 不照面
        let screen = XiangqiPiece(type: .soldier, side: .red)
        let blocked = XiangqiBoard(pieces: [(9, 4, redG), (0, 4, blackG), (5, 4, screen)])
        XCTAssertFalse(blocked.isInCheck(side: .red))
        XCTAssertFalse(blocked.isInCheck(side: .black))
    }

    func testMoveAndUndoRoundTrip() {
        var b = XiangqiBoard()
        // 红炮 (7,1) -> (7,4) 当头炮
        XCTAssertTrue(b.move(fromRow: 7, fromCol: 1, toRow: 7, toCol: 4))
        XCTAssertEqual(b.piece(at: 7, col: 4)?.type, .cannon)
        XCTAssertEqual(b.currentTurn, .black)
        XCTAssertTrue(b.undo())
        XCTAssertEqual(b.currentTurn, .red)
        XCTAssertEqual(b.piece(at: 7, col: 1)?.type, .cannon)
        XCTAssertNil(b.piece(at: 7, col: 4))
    }

    /// 用走法序列重建棋盘应与逐步落子一致
    func testRebuildFromMoves() {
        var b = XiangqiBoard()
        XCTAssertTrue(b.move(fromRow: 7, fromCol: 1, toRow: 7, toCol: 4))
        XCTAssertTrue(b.move(fromRow: 2, fromCol: 1, toRow: 2, toCol: 4))
        let rebuilt = XiangqiBoard(moves: b.moves)
        XCTAssertEqual(rebuilt.grid, b.grid)
        XCTAssertEqual(rebuilt.currentTurn, b.currentTurn)
    }

    func testAIReturnsLegalMoveAtAllDifficulties() {
        let b = XiangqiBoard()
        for diff in AIDifficulty.allCases {
            guard let m = XiangqiAI.bestMove(for: .red, on: b, difficulty: diff) else {
                XCTFail("\(diff.rawValue) 应给出合法走法"); continue
            }
            XCTAssertTrue(b.isLegal(m), "\(diff.rawValue) 走法必须合法")
        }
    }

    /// 红车能一步吃黑将时，AI 必须抓住这步杀
    func testAITakesFreeGeneral() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let chariot = XiangqiPiece(type: .chariot, side: .red)
        let screen = XiangqiPiece(type: .soldier, side: .red)
        // 红帅 (9,3)、黑将 (0,4)；红车 (1,4) 与黑将同列无阻挡，可直吃 (0,4)
        // 另放一红兵 (5,4) 避免两将直接照面导致局面非法
        let b = XiangqiBoard(pieces: [
            (9, 3, redG), (0, 4, blackG), (1, 4, chariot), (5, 4, screen)
        ], turn: .red)
        for diff in AIDifficulty.allCases {
            guard let m = XiangqiAI.bestMove(for: .red, on: b, difficulty: diff) else {
                XCTFail("\(diff.rawValue) 应给出走法"); continue
            }
            XCTAssertEqual(m.toRow, 0, "\(diff.rawValue) 应一步吃黑将")
            XCTAssertEqual(m.toCol, 4)
        }
    }

    /// 不能吃己方棋子，也不能走不符合棋子规则的路线
    func testCannotCaptureOwnPieceOrMoveIllegally() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let chariot = XiangqiPiece(type: .chariot, side: .red)
        let ownSoldier = XiangqiPiece(type: .soldier, side: .red)
        let screen = XiangqiPiece(type: .soldier, side: .red)
        var b = XiangqiBoard(pieces: [
            (9, 4, redG), (0, 4, blackG), (5, 0, chariot), (5, 3, ownSoldier), (4, 4, screen)
        ])
        // 红车不能吃己方兵
        XCTAssertFalse(b.move(fromRow: 5, fromCol: 0, toRow: 5, toCol: 3), "不能吃己方棋子")
        XCTAssertEqual(b.piece(at: 5, col: 0), chariot)
        XCTAssertEqual(b.piece(at: 5, col: 3), ownSoldier)
        XCTAssertTrue(b.moves.isEmpty)
        // 红车不能斜走
        XCTAssertFalse(b.move(fromRow: 5, fromCol: 0, toRow: 4, toCol: 1), "车不能斜走")
        XCTAssertTrue(b.moves.isEmpty)
        // 正常直走仍可执行
        XCTAssertTrue(b.move(fromRow: 5, fromCol: 0, toRow: 5, toCol: 2))
        XCTAssertEqual(b.piece(at: 5, col: 2), chariot)
    }

    /// 白吃对方车的机会，AI 应该抓住而不是随手走
    func testAICapturesFreeChariot() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let redChariot = XiangqiPiece(type: .chariot, side: .red)
        let blackChariot = XiangqiPiece(type: .chariot, side: .black)
        let screen = XiangqiPiece(type: .soldier, side: .red)
        // 红车 (5,0) 可直线吃到黑车 (5,5)，中间无阻挡
        let b = XiangqiBoard(pieces: [
            (9, 4, redG), (0, 4, blackG), (4, 4, screen), (5, 0, redChariot), (5, 5, blackChariot)
        ], turn: .red)
        for diff in [AIDifficulty.medium, .hard] {
            guard let m = XiangqiAI.bestMove(for: .red, on: b, difficulty: diff) else {
                XCTFail("\(diff.rawValue) 应返回走法")
                continue
            }
            XCTAssertEqual(m.toRow, 5, "\(diff.rawValue) 应吃掉黑车")
            XCTAssertEqual(m.toCol, 5, "\(diff.rawValue) 应吃掉黑车")
            XCTAssertEqual(m.captured?.type, .chariot)
        }
    }

    func testGameKindServiceTypes() {
        XCTAssertEqual(GameKind.gomoku.serviceType, "gomoku-bt")
        XCTAssertEqual(GameKind.xiangqi.serviceType, "xiangqi-bt")
        XCTAssertNotEqual(GameKind.gomoku.bonjourService, GameKind.xiangqi.bonjourService)
    }

    func testXiangqiMessageCodecRoundTrip() {
        let messages: [GameMessage] = [
            .xiangqiMove(fromRow: 7, fromCol: 1, toRow: 7, toCol: 4),
            .xiangqiSync(moves: [], turn: .red),
            .xiangqiRole(side: .black),
            .xiangqiResign(side: .red)
        ]
        for m in messages {
            guard let data = MessageCodec.encode(m) else { XCTFail("编码失败: \(m)"); continue }
            XCTAssertEqual(MessageCodec.decode(data), m)
        }
    }

    func testBoardDisplayCoordFlipsForBlackSide() {
        // 红方视角不变：红棋在下（row 9）
        XCTAssertEqual(XiangqiBoardView.displayCoord(row: 9, col: 4, mySide: .red).row, 9)
        XCTAssertEqual(XiangqiBoardView.displayCoord(row: 9, col: 4, mySide: .red).col, 4)
        // 黑方视角旋转 180°：黑将（row 0, col 4）显示到下方正中
        XCTAssertEqual(XiangqiBoardView.displayCoord(row: 0, col: 4, mySide: .black).row, 9)
        XCTAssertEqual(XiangqiBoardView.displayCoord(row: 0, col: 4, mySide: .black).col, 4)
        // 黑方左车（row 0, col 0）显示到右下角，点选映射自逆
        let d = XiangqiBoardView.displayCoord(row: 0, col: 0, mySide: .black)
        XCTAssertEqual(d.row, 9)
        XCTAssertEqual(d.col, 8)
        let back = XiangqiBoardView.displayCoord(row: d.row, col: d.col, mySide: .black)
        XCTAssertEqual(back.row, 0)
        XCTAssertEqual(back.col, 0)
    }

    func testCheckHintAndGeneralHighlight() {
        let redG = XiangqiPiece(type: .general, side: .red)
        let blackG = XiangqiPiece(type: .general, side: .black)
        let redR = XiangqiPiece(type: .chariot, side: .red)
        // 红车在 (0,0) 直冲黑将 (0,4)，红将避开同列以防将帅照面
        let checking = XiangqiBoard(pieces: [(9, 3, redG), (0, 4, blackG), (0, 0, redR)])
        XCTAssertTrue(checking.isInCheck(side: .black))
        XCTAssertFalse(checking.isInCheck(side: .red))
        XCTAssertEqual(checking.generalPosition(for: .black), XiangqiCoord(row: 0, col: 4))

        let vm = XiangqiGameViewModel(mode: .singlePlayer(difficulty: .easy, humanSide: .red))
        vm.board = checking
        XCTAssertEqual(vm.checkSide, .black)
        XCTAssertTrue(vm.statusText.contains("将军"))
        XCTAssertTrue(vm.statusText.contains("对方需解将"))

        // 红车移开后将军解除
        vm.board = XiangqiBoard(pieces: [(9, 5, redG), (0, 3, blackG), (5, 0, redR)])
        XCTAssertNil(vm.checkSide)
        XCTAssertFalse(vm.statusText.contains("将军"))
    }
}
