import XCTest
@testable import Gomoku

/// 蓝牙连接日志（诊断面板）相关的单元测试
final class BluetoothLogTests: XCTestCase {

    func testKeepsLatestThirtyEntries() {
        let store = BluetoothLogStore()
        let start = Date(timeIntervalSince1970: 1_000)
        for i in 0..<35 {
            store.record("事件\(i)", at: start.addingTimeInterval(Double(i) * 5))
        }
        XCTAssertEqual(store.entries.count, 30)
        // 最新的在最前，最旧的 5 条被挤掉
        XCTAssertEqual(store.entries.first?.text, "事件34")
        XCTAssertEqual(store.entries.last?.text, "事件5")
    }

    func testRepeatsWithinWindowAreMerged() {
        let store = BluetoothLogStore()
        let t0 = Date(timeIntervalSince1970: 2_000)
        store.record("发 ready", at: t0)
        store.record("发 ready", at: t0.addingTimeInterval(0.8))
        store.record("发 ready", at: t0.addingTimeInterval(1.6))
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.entries.first?.repeatCount, 3)

        // 超过合并窗口后另起一条
        store.record("发 ready", at: t0.addingTimeInterval(4.0))
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries.first?.repeatCount, 1)
        XCTAssertEqual(store.entries.last?.repeatCount, 3)
    }

    func testDifferentMessagesAreNotMerged() {
        let store = BluetoothLogStore()
        let t0 = Date(timeIntervalSince1970: 3_000)
        store.record("连接成功：iPhone", at: t0)
        store.record("开始广播房间", at: t0.addingTimeInterval(0.2))
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertEqual(store.entries.first?.text, "开始广播房间")
    }

    func testSentAndReceivedCountsAndSummaries() {
        let store = BluetoothLogStore()
        XCTAssertEqual(store.sentSummary, "无")
        XCTAssertEqual(store.receivedSummary, "无")

        store.recordSent("ready", bytes: 12)
        store.recordSent("ready", bytes: 12)
        store.recordSent("sync", bytes: 80)
        store.recordReceived("role", bytes: 20)
        store.recordReceived("ready", bytes: 10)

        XCTAssertEqual(store.sentCounts["ready"], 2)
        XCTAssertEqual(store.sentCounts["sync"], 1)
        XCTAssertEqual(store.receivedCounts["role"], 1)
        XCTAssertEqual(store.receivedCounts["ready"], 1)
        // 条数多的在前，同条数按名称排序
        XCTAssertEqual(store.sentSummary, "ready×2、sync×1")
        XCTAssertEqual(store.receivedSummary, "ready×1、role×1")
    }

    func testClearResetsEntriesAndCounts() {
        let store = BluetoothLogStore()
        store.recordSent("ready", bytes: 12)
        store.recordReceived("role", bytes: 20)
        store.record("连接成功")
        XCTAssertFalse(store.entries.isEmpty)

        store.clear()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertEqual(store.sentSummary, "无")
        XCTAssertEqual(store.receivedSummary, "无")
    }

    func testCopyTextIsChronologicalWithSummary() {
        let store = BluetoothLogStore()
        let t0 = Date(timeIntervalSince1970: 4_000)
        store.record("第一条", at: t0)
        store.record("第二条", at: t0.addingTimeInterval(5))
        store.record("第一条", at: t0.addingTimeInterval(10)) // 超过合并窗口，另起一条
        let text = store.copyText()
        let firstRange = text.range(of: "第一条")
        let secondRange = text.range(of: "第二条")
        XCTAssertNotNil(firstRange)
        XCTAssertNotNil(secondRange)
        // 复制内容按时间正序：最早的「第一条」在「第二条」之前
        if let f = firstRange, let s = secondRange {
            XCTAssertLessThan(f.lowerBound, s.lowerBound)
        }
        XCTAssertTrue(text.contains("发送：无"))
        XCTAssertTrue(text.contains("接收：无"))
    }

    func testGameMessageLogNames() {
        XCTAssertEqual(GameMessage.ready.logName, "ready")
        XCTAssertEqual(GameMessage.tfReady.logName, "tfReady")
        XCTAssertEqual(GameMessage.archeryReady.logName, "archeryReady")
        XCTAssertEqual(GameMessage.sync(moves: [], turn: .black).logName, "sync")
        XCTAssertEqual(GameMessage.xiangqiSync(moves: [], turn: .red).logName, "xiangqiSync")
        XCTAssertEqual(GameMessage.archeryShot(round: 1, shooter: .host, vx: 0, vy: 0,
                                               launchTime: 0, simulation: nil).logName, "archeryShot")
        XCTAssertEqual(GameMessage.decline("原因").logName, "decline")
    }

    func testDisconnectRecordsSource() {
        let shared = BluetoothLogStore.shared
        shared.clear()
        let service = BluetoothService()
        service.disconnect(source: "单元测试")
        XCTAssertTrue(shared.entries.contains { $0.text.contains("断开连接") && $0.text.contains("单元测试") })
        shared.clear()
    }

    func testBindAndUnbindAreLogged() {
        let shared = BluetoothLogStore.shared
        shared.clear()
        final class Owner {}
        let service = BluetoothService()
        let owner = Owner()
        service.bind(owner: owner, message: { _ in })
        service.unbind(owner: owner)
        XCTAssertTrue(shared.entries.contains { $0.text.contains("界面绑定对局回调") })
        XCTAssertTrue(shared.entries.contains { $0.text.contains("界面解绑对局回调") })
        shared.clear()
    }
}
