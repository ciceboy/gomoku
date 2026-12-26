import SwiftUI

/// 对局界面（竖屏：顶部状态栏 + 棋盘占满宽度 + 底部操作栏）
struct GameView: View {
    @StateObject var vm: GameViewModel
    let onBackToMenu: () -> Void

    /// ViewModel 只在这里以 autoclosure 形式交给 StateObject：
    /// 即使 SwiftUI 重绘时多次调用菜单的 fullScreenCover 闭包，也不会反复创建 ViewModel。
    init(mode: GameMode, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: GameViewModel(mode: mode))
        self.onBackToMenu = onBackToMenu
    }

    private var canPlay: Bool {
        vm.board.currentTurn == vm.myStone && !vm.aiThinking
            && vm.pendingRequest == nil
            && vm.board.result == .ongoing
            && !vm.disconnected && !vm.reconnecting
    }

    var body: some View {
        VStack(spacing: 8) {
            // 顶部状态栏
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

                Image(systemName: "circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(vm.myStone == .black ? .black : .white)
                    .overlay(Circle().stroke(Color.primary, lineWidth: 1))
                    .frame(width: 24, height: 24)

                VStack(spacing: 1) {
                    Text(vm.statusText)
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.leading)
                    modeSubtitle
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                if case .bluetooth = vm.mode {
                    BluetoothLogButton()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            // 棋盘：占满宽度，并在顶部状态栏与底部操作栏之间垂直居中
            Spacer(minLength: 0)

            BoardView(board: vm.board, myStone: vm.myStone, canPlay: canPlay) { r, c in
                vm.play(row: r, col: c)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 6)

            Spacer(minLength: 0)

            // 底部操作栏
            HStack(spacing: 10) {
                Button { vm.requestUndo() } label: {
                    Label("悔棋", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button { vm.requestRestart() } label: {
                    Label("重开", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) { vm.resign() } label: {
                    Label("认输", systemImage: "flag")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Color(red: 0.96, green: 0.94, blue: 0.90).ignoresSafeArea())
        .overlay {
            if vm.showResult && vm.pendingRequest == nil { resultOverlay }
        }
        .overlay {
            if let req = vm.pendingRequest { requestOverlay(req) }
        }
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

    private var modeSubtitle: Text {
        switch vm.mode {
        case .singlePlayer(let difficulty, _):
            return Text("单机 · \(difficulty.rawValue)")
        case .bluetooth:
            return Text("蓝牙对战 · \(BluetoothService.shared.peerName ?? "附近设备")")
        }
    }

    private func requestOverlay(_ request: RequestKind) -> some View {
        let title = request == .undo ? "对方请求悔棋" : "对方请求再来一局"
        return ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(title).font(.headline)
                HStack(spacing: 16) {
                    Button("拒绝") { vm.respond(to: request, accept: false) }
                        .buttonStyle(.bordered)
                    Button("同意") { vm.respond(to: request, accept: true) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(40)
        }
    }

    private var disconnectedOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 16) {
                if vm.reconnecting {
                    ProgressView()
                        .scaleEffect(1.4)
                    Text("正在重连…").font(.title2.bold())
                    Text("请在两台设备上都点「重新连接」，连上后会自动同步当前棋局继续")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("取消") { vm.cancelReconnect() }
                            .buttonStyle(.bordered)
                    }
                } else {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("连接已断开").font(.title2.bold())
                    Text("对手掉线或信号不稳定，可重新连接继续当前棋局")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("返回主页") {
                            vm.leaveToMenu()
                            onBackToMenu()
                        }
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
    }

    private var resultOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 18) {
                Text(resultTitle).font(.largeTitle.bold())
                Text(resultSubtitle).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    Button("返回主页") {
                        vm.leaveToMenu()
                        onBackToMenu()
                    }
                    .buttonStyle(.bordered)
                    Button("再来一局") { vm.requestRestart() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .padding(40)
        }
    }

    private var resultTitle: String {
        switch vm.board.result {
        case .win(let stone, _):
            switch vm.mode {
            case .singlePlayer:
                return stone == vm.myStone ? "你赢了！" : "AI 获胜"
            case .bluetooth:
                return stone == vm.myStone ? "你赢了！" : "对方获胜"
            }
        case .draw: return "平局"
        case .ongoing: return ""
        }
    }

    private var resultSubtitle: String {
        if case .win(let stone, _) = vm.board.result, stone == vm.myStone {
            return "恭喜 \(stone.displayName) 连成五子"
        }
        return "共落 \(vm.board.moves.count) 子"
    }
}
