import XCTest
@testable import Gomoku

/// 蓝牙回调归属与握手消息的回归测试：
/// 防止 SwiftUI 重绘产生临时 ViewModel 时误清对局页的回调 / 误断会话。
final class BluetoothBindingTests: XCTestCase {

    private final class DummyOwner {}

    func testUnbindFromOldOwnerKeepsNewBindings() {
        let service = BluetoothService()
        let old = DummyOwner()
        let current = DummyOwner()
        var received: [String] = []

        service.bind(owner: old, message: { _ in received.append("old") })
        service.bind(owner: current, message: { _ in received.append("current") })

        // 旧页面迟到的解绑不应影响新页面的回调
        service.unbind(owner: old)
        XCTAssertNotNil(service.onMessage)

        service.onMessage?(.ready)
        XCTAssertEqual(received, ["current"])
    }

    func testUnbindFromCurrentOwnerClearsCallbacks() {
        let service = BluetoothService()
        let owner = DummyOwner()
        service.bind(owner: owner,
                     message: { _ in },
                     connected: {},
                     disconnected: {},
                     connectFailed: {})
        XCTAssertNotNil(service.onMessage)
        XCTAssertNotNil(service.onConnected)
        XCTAssertNotNil(service.onDisconnected)
        XCTAssertNotNil(service.onConnectFailed)

        service.unbind(owner: owner)
        XCTAssertNil(service.onMessage)
        XCTAssertNil(service.onConnected)
        XCTAssertNil(service.onDisconnected)
        XCTAssertNil(service.onConnectFailed)
    }

    func testLeaveToMenuUnbindsBluetoothCallbacks() {
        let shared = BluetoothService.shared
        shared.setGameKind(.gomoku)
        let vm = GameViewModel(mode: .bluetooth)
        XCTAssertNotNil(shared.onMessage)

        vm.leaveToMenu()
        XCTAssertNil(shared.onMessage)
        XCTAssertNil(shared.onDisconnected)
    }

    func testBluetoothVMDeinitDoesNotTouchSessionState() {
        let shared = BluetoothService.shared
        shared.setGameKind(.xiangqi)
        // 模拟 SwiftUI 重绘时创建后立即丢弃的临时 ViewModel
        weak var discarded: XiangqiGameViewModel?
        do {
            let temp = XiangqiGameViewModel(mode: .bluetooth)
            discarded = temp
            XCTAssertNotNil(shared.onMessage)
        }
        XCTAssertNil(discarded)
        // 临时 ViewModel 被销毁后，回调引用仍在（等待真正离开对局时由 unbind 清理）
        XCTAssertNotNil(shared.onMessage)
    }

    func testPingMessageRoundTrip() {
        let data = MessageCodec.encode(.ping)
        XCTAssertNotNil(data)
        XCTAssertEqual(MessageCodec.decode(data!), GameMessage.ping)
        XCTAssertEqual(GameMessage.ping.logName, "ping")
    }

    func testReadyMessageRoundTrip() {
        let data = MessageCodec.encode(.ready)
        XCTAssertNotNil(data)
        XCTAssertEqual(MessageCodec.decode(data!), GameMessage.ready)
    }
}
