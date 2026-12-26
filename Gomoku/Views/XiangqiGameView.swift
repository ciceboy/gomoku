import SwiftUI

/// 中国象棋对局界面（竖屏：顶部状态栏 + 棋盘 + 底部操作栏）
struct XiangqiGameView: View {
    @StateObject var vm: XiangqiGameViewModel
    let onBackToMenu: () -> Void

    /// ViewModel 只在这里以 autoclosure 形式交给 StateObject，避免重绘时反复创建。
    init(mode: XiangqiGameMode, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: XiangqiGameViewModel(mode: mode))
        self.onBackToMenu = onBackToMenu
    }

    private var canPlay: Bool {
        vm.board.currentTurn == vm.mySide && !vm.aiThinking
            && vm.pendingRequest == nil
            && vm.board.result == .ongoing
            && !vm.disconnected && !vm.reconnecting
    }

    var body: some View {
        VStack(spacing: 8) {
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

                Circle()
                    .fill(vm.mySide == .red ? Color(red: 0.78, green: 0.16, blue: 0.12) : Color(red: 0.18, green: 0.16, blue: 0.15))
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(Color.primary.opacity(0.35), lineWidth: 1))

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

            Spacer(minLength: 8)

            XiangqiBoardView(board: vm.board, mySide: vm.mySide,
                             selected: vm.selected,
                             legalTargets: vm.legalTargetsForSelection,
                             canPlay: canPlay) { r, c in
                vm.tap(row: r, col: c)
            }
            .aspectRatio(0.9, contentMode: .fit)
            .padding(.horizontal, 6)

            Spacer(minLength: 8)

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
                    ProgressView().scaleEffect(1.4)
                    Text("正在重连…").font(.title2.bold())
                    Text("请在两台设备上都点「重新连接」，连上后会自动同步当前棋局继续")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("取消") { vm.cancelReconnect() }.buttonStyle(.bordered)
                } else {
                    Image(systemName: "wifi.slash").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("连接已断开").font(.title2.bold())
                    Text("对手掉线或信号不稳定，可重新连接继续当前棋局")
                        .font(.subheadline).foregroundStyle(.secondary)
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
    }

    private var resultOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 18) {
                Text(resultTitle).font(.largeTitle.bold())
                Text(resultSubtitle).font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    Button("返回主页") { vm.leaveToMenu(); onBackToMenu() }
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
        case .win(let side, _):
            switch vm.mode {
            case .singlePlayer:
                return side == vm.mySide ? "你赢了！" : "AI 获胜"
            case .bluetooth:
                return side == vm.mySide ? "你赢了！" : "对方获胜"
            }
        case .draw: return "和棋"
        case .ongoing: return ""
        }
    }

    private var resultSubtitle: String {
        switch vm.board.result {
        case .win(let side, let reason): return "\(side.displayName)\(reason)，共 \(vm.board.moves.count) 步"
        case .draw: return "共 \(vm.board.moves.count) 步"
        case .ongoing: return ""
        }
    }
}
