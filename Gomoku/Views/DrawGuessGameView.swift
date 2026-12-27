import SwiftUI

/// 你画我猜对局界面：画布 + 画笔工具 / 猜词输入 + 计分计时
struct DrawGuessGameView: View {
    @StateObject var vm: DrawGuessGameViewModel
    let onBackToMenu: () -> Void

    @State private var colorIndex = 0
    @State private var widthIndex = 1
    @State private var guessText = ""
    @State private var currentStrokeID: UUID?
    @State private var lastSentPoint: DrawPoint?
    @FocusState private var guessFocused: Bool

    init(totalRounds: Int, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: DrawGuessGameViewModel(totalRounds: totalRounds))
        self.onBackToMenu = onBackToMenu
    }

    private let palette: [Color] = [.black, .red, .blue, .green, .orange, .purple]

    var body: some View {
        VStack(spacing: 12) {
            header
            scoreBar
            canvas
                .padding(.horizontal, 12)
            bottomArea
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.96, green: 0.94, blue: 0.98),
                                    Color(red: 0.86, green: 0.82, blue: 0.93)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .overlay {
            if vm.disconnected || vm.reconnecting { disconnectedOverlay }
        }
        .overlay(alignment: .top) {
            if let toast = vm.toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 8)
            }
        }
    }

    private var header: some View {
        HStack {
            Button {
                vm.leaveToMenu()
                onBackToMenu()
            } label: {
                Label("菜单", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
            VStack(spacing: 2) {
                Text("你画我猜 · 第 \(vm.state.round)/\(vm.state.totalRounds) 轮")
                    .font(.headline)
                Text(roleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(timeText)
                .font(.system(.headline, design: .monospaced))
                .foregroundColor(vm.state.secondsLeft <= 10 && vm.state.phase == .drawing ? .red : .primary)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var roleText: String {
        switch vm.state.phase {
        case .waiting: return "等待对手就绪…"
        case .drawing: return vm.iAmDrawer ? "你来画" : "你来猜"
        case .roundEnd: return "本轮结束"
        case .finished: return "全部结束"
        }
    }

    private var timeText: String {
        let s = max(0, vm.state.secondsLeft)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private var scoreBar: some View {
        HStack(spacing: 12) {
            scoreChip(title: "我", score: vm.myScore, highlighted: vm.iAmDrawer)
            scoreChip(title: "对方", score: vm.opponentScore, highlighted: !vm.iAmDrawer)
        }
        .padding(.horizontal, 12)
    }

    private func scoreChip(title: String, score: Int, highlighted: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Text("\(score) 分").font(.headline)
            if highlighted && vm.state.phase == .drawing {
                Image(systemName: "pencil.tip")
                    .font(.caption)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.white)
                    .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                Canvas { context, size in
                    for stroke in vm.state.strokes {
                        guard stroke.points.count > 1 else {
                            if let p = stroke.points.first {
                                let r = CGFloat(stroke.width) * size.width / 2
                                let rect = CGRect(x: CGFloat(p.x) * size.width - r, y: CGFloat(p.y) * size.height - r,
                                                  width: r * 2, height: r * 2)
                                context.fill(Path(ellipseIn: rect),
                                             with: .color(palette[min(stroke.colorIndex, palette.count - 1)]))
                            }
                            continue
                        }
                        var path = Path()
                        path.move(to: CGPoint(x: CGFloat(stroke.points[0].x) * size.width,
                                              y: CGFloat(stroke.points[0].y) * size.height))
                        for p in stroke.points.dropFirst() {
                            path.addLine(to: CGPoint(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height))
                        }
                        context.stroke(path,
                                       with: .color(palette[min(stroke.colorIndex, palette.count - 1)]),
                                       style: StrokeStyle(lineWidth: CGFloat(stroke.width) * size.width,
                                                          lineCap: .round, lineJoin: .round))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))

                if vm.state.phase == .waiting {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("等待对手进入…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gesture(drawGesture(side: side))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func drawGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard vm.state.phase == .drawing, vm.iAmDrawer, side > 0 else { return }
                let point = DrawPoint(x: Double(min(max(value.location.x / side, 0), 1)),
                                      y: Double(min(max(value.location.y / side, 0), 1)))
                if currentStrokeID == nil {
                    currentStrokeID = UUID()
                    lastSentPoint = point
                    vm.sendStroke(DrawStroke(id: currentStrokeID!, points: [point],
                                             colorIndex: colorIndex,
                                             width: DrawGuessPalette.widths[widthIndex]))
                    return
                }
                if let last = lastSentPoint {
                    let dx = point.x - last.x, dy = point.y - last.y
                    guard dx * dx + dy * dy > 0.00002 else { return }
                }
                lastSentPoint = point
                vm.sendStroke(DrawStroke(id: currentStrokeID!, points: [point],
                                         colorIndex: colorIndex,
                                         width: DrawGuessPalette.widths[widthIndex]))
            }
            .onEnded { _ in
                currentStrokeID = nil
                lastSentPoint = nil
            }
    }

    @ViewBuilder
    private var bottomArea: some View {
        switch vm.state.phase {
        case .waiting:
            Text("连上后自动开始，第一轮由主机画")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(height: 96)
        case .drawing:
            if vm.iAmDrawer {
                drawerTools
            } else {
                guesserTools
            }
        case .roundEnd, .finished:
            roundEndArea
        }
    }

    private var drawerTools: some View {
        VStack(spacing: 10) {
            HStack {
                Text("题目：")
                    .foregroundStyle(.secondary)
                Text(vm.state.word)
                    .font(.title3.bold())
                Spacer()
                Button("放弃本轮", role: .destructive) { vm.skipRound() }
                    .font(.subheadline)
            }
            HStack(spacing: 10) {
                ForEach(palette.indices, id: \.self) { idx in
                    Button { colorIndex = idx } label: {
                        Circle()
                            .fill(palette[idx])
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(colorIndex == idx ? Color.accentColor : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                ForEach(DrawGuessPalette.widths.indices, id: \.self) { idx in
                    Button { widthIndex = idx } label: {
                        Circle()
                            .fill(.primary)
                            .frame(width: CGFloat(6 + idx * 5), height: CGFloat(6 + idx * 5))
                            .frame(width: 30, height: 30)
                            .background(widthIndex == idx ? Color.primary.opacity(0.12) : .clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                Button { vm.undoStroke() } label: {
                    Label("撤销一笔", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) { vm.clearCanvas() } label: {
                    Label("清空画布", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            guessHistory
        }
    }

    private var guesserTools: some View {
        VStack(spacing: 10) {
            Text("对方正在画，猜猜是什么（\(vm.state.word.count) 个字）")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                TextField("输入你的猜测", text: $guessText)
                    .textFieldStyle(.roundedBorder)
                    .focused($guessFocused)
                    .submitLabel(.send)
                    .onSubmit { submitGuess() }
                Button("猜") { submitGuess() }
                    .buttonStyle(.borderedProminent)
                    .disabled(guessText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            guessHistory
        }
    }

    private func submitGuess() {
        vm.submitGuess(guessText)
        guessText = ""
    }

    @ViewBuilder
    private var guessHistory: some View {
        if !vm.state.guesses.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.state.guesses) { entry in
                        Text(entry.correct ? "✓ \(entry.text)" : entry.text)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(entry.correct ? Color.green.opacity(0.2) : Color.primary.opacity(0.08),
                                        in: Capsule())
                    }
                }
            }
            .frame(height: 28)
        } else {
            Color.clear.frame(height: 28)
        }
    }

    private var roundEndArea: some View {
        VStack(spacing: 10) {
            if let result = vm.state.lastResult {
                Text(result)
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            Text("答案是「\(vm.state.word)」")
                .foregroundStyle(.secondary)
            if vm.state.phase == .finished {
                Text(finalText)
                    .font(.title3.bold())
                Button {
                    vm.nextRound()
                } label: {
                    Label("再来一局", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button {
                    vm.nextRound()
                } label: {
                    Label("下一轮（换人画）", systemImage: "arrow.right.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .frame(minHeight: 96)
    }

    private var finalText: String {
        if vm.myScore > vm.opponentScore { return "你赢了！" }
        if vm.myScore < vm.opponentScore { return "对方赢了" }
        return "平局"
    }

    private var disconnectedOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                if vm.reconnecting {
                    ProgressView()
                    Text("正在重新连接…")
                    Button("取消") { vm.cancelReconnect() }
                } else {
                    Text("对手已断开连接")
                        .font(.headline)
                    Text("两台都点「重新连接」可回到本局")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("重新连接") { vm.reconnect() }
                        .buttonStyle(.borderedProminent)
                    Button("返回菜单") {
                        vm.leaveToMenu()
                        onBackToMenu()
                    }
                }
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal, 40)
        }
    }
}
