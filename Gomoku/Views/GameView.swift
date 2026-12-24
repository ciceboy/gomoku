import SwiftUI

/// 对局界面（横屏：左侧棋盘占满高度，右侧状态与操作栏）
struct GameView: View {
    @StateObject var vm: GameViewModel
    let onBackToMenu: () -> Void

    private var canPlay: Bool {
        vm.board.currentTurn == vm.myStone && !vm.aiThinking
            && vm.pendingRequest == nil
            && vm.board.result == .ongoing
            && !vm.disconnected && !vm.reconnecting
    }

    var body: some View {
        HStack(spacing: 0) {
            // 棋盘：占满整个高度
            BoardView(board: vm.board, myStone: vm.myStone, canPlay: canPlay) { r, c in
                vm.play(row: r, col: c)
            }
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 右侧控制栏
            VStack(spacing: 12) {
                HStack {
                    Button {
                        vm.leaveToMenu()
                        onBackToMenu()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.title3)
                            .frame(width: 40, height: 40)
                    }
                    Spacer()
                    Image(systemName: "circle.fill")
                        .font(.title3)
                        .foregroundStyle(vm.myStone == .black ? .black : .white)
                        .overlay(Circle().stroke(Color.primary, lineWidth: 1))
                        .frame(width: 32, height: 32)
                }

                VStack(spacing: 4) {
                    Text(vm.statusText)
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.center)
                    modeSubtitle
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Spacer()

                VStack(spacing: 10) {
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

                Spacer()
            }
            .padding(12)
            .frame(width: 150)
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
