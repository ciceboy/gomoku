import SwiftUI

/// 对局界面
struct GameView: View {
    @StateObject var vm: GameViewModel
    let onBackToMenu: () -> Void

    private var canPlay: Bool {
        vm.board.currentTurn == vm.myStone && !vm.aiThinking
            && vm.pendingRequest == nil
            && vm.board.result == .ongoing
    }

    var body: some View {
        VStack(spacing: 10) {
            // 顶部状态栏
            HStack {
                Button {
                    vm.leaveToMenu()
                    onBackToMenu()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(vm.statusText)
                        .font(.headline)
                    modeSubtitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "circle.fill")
                    .font(.title3)
                    .foregroundStyle(vm.myStone == .black ? .black : .white)
                    .overlay(Circle().stroke(Color.primary, lineWidth: 1))
                    .frame(width: 44, height: 44)
            }
            .padding(.horizontal, 8)

            // 棋盘
            BoardView(board: vm.board, myStone: vm.myStone, canPlay: canPlay) { r, c in
                vm.play(row: r, col: c)
            }
            .padding(.horizontal, 6)

            // 操作栏
            HStack(spacing: 12) {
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
            .padding(.bottom, 8)
        }
        .background(Color(red: 0.96, green: 0.94, blue: 0.90).ignoresSafeArea())
        .overlay {
            if let req = vm.pendingRequest {
                requestOverlay(req)
            }
        }
        .overlay {
            if vm.showResult { resultOverlay }
        }
        .overlay {
            if vm.disconnected { disconnectedOverlay }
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
                Image(systemName: "wifi.slash")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text("连接已断开").font(.title2.bold())
                Text("对手掉线或信号不稳定，可返回主页重新创建/加入房间")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("返回主页重连") {
                    vm.leaveToMenu()
                    onBackToMenu()
                }
                .buttonStyle(.borderedProminent)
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
