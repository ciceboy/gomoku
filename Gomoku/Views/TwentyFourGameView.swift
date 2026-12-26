import SwiftUI

/// 24 点对局界面：单人挑战 / 蓝牙竞速 / 蓝牙抢答
struct TwentyFourGameView: View {
    @StateObject var vm: TwentyFourGameViewModel
    let onBackToMenu: () -> Void

    /// ViewModel 只在这里以 autoclosure 形式交给 StateObject，避免重绘时反复创建。
    init(mode: TwentyFourGameMode, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: TwentyFourGameViewModel(mode: mode))
        self.onBackToMenu = onBackToMenu
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.97, green: 0.95, blue: 0.90),
                                    Color(red: 0.89, green: 0.83, blue: 0.72)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                header
                if vm.waitingStart {
                    Spacer()
                    waitingView
                    Spacer()
                } else {
                    GeometryReader { geo in
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 12) {
                                numberCards
                                expressionBox
                                hintArea
                                actionArea
                            }
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity,
                                   minHeight: geo.size.height,
                                   alignment: .center)
                        }
                    }
                }
            }

            if vm.countdown > 0 {
                countdownOverlay
            }
        }
        .overlay {
            if vm.showResult { resultOverlay }
        }
        .overlay {
            if vm.disconnected && !vm.showResult { disconnectedOverlay }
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

    // MARK: - 顶部栏

    private var header: some View {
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

            VStack(alignment: .leading, spacing: 1) {
                Text("24点 · \(vm.modeTitle)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(vm.progressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(vm.formattedTime(vm.elapsed))
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.secondary)
            if case .bluetooth = vm.mode {
                BluetoothLogButton()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    // MARK: - 题目与算式

    @ViewBuilder
    private var numberCards: some View {
        HStack(spacing: 10) {
            ForEach(vm.terms) { term in
                let selected = vm.selectedTermID == term.id
                Button {
                    vm.tapTerm(term.id)
                } label: {
                    VStack(spacing: 2) {
                        if term.isComposite {
                            Text(term.expression)
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        Text(term.displayValue)
                            .font(.system(size: term.displayValue.count > 3 ? 26 : 34,
                                          weight: .bold, design: .rounded))
                            .foregroundStyle(Color.black.opacity(0.86))
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 76)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(selected ? Color(red: 0.99, green: 0.88, blue: 0.62)
                                           : Color.white.opacity(0.88))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(selected ? Color(red: 0.82, green: 0.45, blue: 0.14)
                                             : Color(red: 0.78, green: 0.55, blue: 0.30).opacity(0.55),
                                    lineWidth: selected ? 2.5 : 1.5)
                    )
                    .shadow(color: .black.opacity(selected ? 0.14 : 0), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(!vm.canInput)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .animation(.easeInOut(duration: 0.16), value: vm.terms)
    }

    private var expressionBox: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.black.opacity(0.06))
            if vm.logText.isEmpty {
                Text("点数字卡 → 点运算符 → 点另一张卡合并")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(vm.logText)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 14)
                        .lineLimit(1)
                }
            }
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var hintArea: some View {
        if let hint = vm.phaseHint {
            Text(hint)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
        } else if let hint = vm.stepHint {
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
        } else if vm.isSingle {
            Text(vm.calcMode.ruleHint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 抢答区 / 键盘

    @ViewBuilder
    private var actionArea: some View {
        if case .bluetooth(.buzz, _) = vm.mode {
            buzzArea
        } else if vm.keypadActive {
            keypad
        }
    }

    @ViewBuilder
    private var buzzArea: some View {
        let phase = vm.buzzPhase ?? .waiting
        switch phase {
        case .open:
            Button {
                vm.buzzTapped()
            } label: {
                Text(vm.buzzedLocally ? "已抢答，等待确认…" : "抢答！")
                    .font(.title2.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!vm.canBuzz)
            .padding(.horizontal, 16)
            .padding(.top, 4)
        case .answering, .secondChance:
            if vm.keypadActive {
                keypad
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("等待对方作答…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
        case .reveal:
            Text("即将进入下一题…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        default:
            EmptyView()
        }
    }

    private var keypad: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                keyButton("+", enabled: vm.canInput, selected: vm.selectedOp == "+") {
                    vm.selectOperator("+")
                }
                keyButton("−", enabled: vm.canInput, selected: vm.selectedOp == "-") {
                    vm.selectOperator("-")
                }
                keyButton("×", enabled: vm.canInput, selected: vm.selectedOp == "*") {
                    vm.selectOperator("*")
                }
                keyButton("÷", enabled: vm.canInput, selected: vm.selectedOp == "/") {
                    vm.selectOperator("/")
                }
            }
            HStack(spacing: 10) {
                keyButton("撤销", enabled: vm.canUndo) { vm.undoStep() }
                keyButton("重来", enabled: vm.canReset) { vm.resetCalc() }
            }

            if vm.isSingle {
                Button {
                    vm.skipSingle()
                } label: {
                    Text("跳过这题")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 16)
    }

    private func keyButton(_ title: String, enabled: Bool, selected: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: title.count > 1 ? 16 : 22, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color.white : Color.black.opacity(enabled ? 0.85 : 0.35))
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(selected ? Color(red: 0.80, green: 0.42, blue: 0.16)
                                   : Color.white.opacity(enabled ? 0.9 : 0.42)))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(selected ? Color.clear : Color.black.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: - 等待 / 倒计时 / 结算 / 断线

    private var waitingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .scaleEffect(1.3)
            Text(vm.isHostSide ? "等待对手进入对局…" : "等待主机开始…")
                .font(.headline)
            Text("双方设备都进入对局后会自动开始倒计时")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var countdownOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 4) {
                Text("准备")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                Text("\(vm.countdown)")
                    .font(.system(size: 80, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }

    private var resultOverlay: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(vm.resultTitle)
                    .font(.largeTitle.bold())
                Text(vm.resultSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("返回主页") {
                        vm.leaveToMenu()
                        onBackToMenu()
                    }
                    .buttonStyle(.bordered)
                    Button(vm.rematchTitle) {
                        vm.rematch()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!vm.canRematch)
                }
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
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
                Text("连接已断开")
                    .font(.title2.bold())
                Text("对手掉线或信号不稳定，请返回主页重新连接")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("返回主页") {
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
}
