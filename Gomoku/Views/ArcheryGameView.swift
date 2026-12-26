import SwiftUI

/// 弓箭对决界面：单人 3 血对决 / 蓝牙 10 局 + 5:5 加赛
struct ArcheryGameView: View {
    @StateObject var vm: ArcheryGameViewModel
    let onBackToMenu: () -> Void

    /// ViewModel 只在这里以 autoclosure 形式交给 StateObject，避免重绘时反复创建。
    init(mode: ArcheryGameMode, onBackToMenu: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: ArcheryGameViewModel(mode: mode))
        self.onBackToMenu = onBackToMenu
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.97, green: 0.94, blue: 0.86),
                                    Color(red: 0.90, green: 0.82, blue: 0.68)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 8) {
                header
                hpBar

                if let state = vm.state {
                    GeometryReader { geo in
                        let ratio = CGFloat(ArcheryArena.width / ArcheryArena.height)
                        let maxW = max(0, geo.size.width - 16)
                        let maxH = max(0, geo.size.height - 8)
                        let boardW = min(maxW, maxH * ratio)
                        let boardH = boardW / ratio
                        ArcheryBoardView(state: state,
                                         mySide: vm.mySide,
                                         arrowPosition: vm.arrowPosition,
                                         arrowAngle: vm.arrowAngle,
                                         hitMarker: vm.hitMarker,
                                         hitSide: vm.hitSide,
                                         aimAngle: vm.aimAngle,
                                         aimPower: vm.aimPower,
                                         canShoot: vm.canShoot,
                                         onAim: { dx, dy in vm.updateAim(dragX: dx, dragY: dy) },
                                         onFire: { dx, dy in vm.fireAim(dragX: dx, dragY: dy) },
                                         onCancelAim: { vm.cancelAim() })
                        .frame(width: boardW, height: boardH)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                } else {
                    Spacer()
                    waitingView
                    Spacer()
                }

                Text(vm.phaseHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 30)
                    .padding(.horizontal, 16)
            }
            .padding(.top, 4)

            if let banner = vm.roundBannerText {
                roundBanner(banner)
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
        .animation(.easeInOut(duration: 0.2), value: vm.roundBannerText)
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
                Text("弓箭对决")
                    .font(.headline)
                Text(vm.progressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer()
            Text(vm.modeTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            if !vm.isSingle {
                BluetoothLogButton()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    // MARK: - 血量与局分

    private var hpBar: some View {
        let leftIsMe = vm.mySide == .host
        let leftName = leftIsMe ? "你" : "对手"
        let rightName = leftIsMe ? "对手" : "你"
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(leftName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                heartRow(vm.hostHP)
            }
            Spacer()
            VStack(spacing: 2) {
                if vm.isSingle {
                    Text("3 血对决")
                        .font(.subheadline.weight(.bold))
                } else {
                    Text("\(vm.myRoundsWon) : \(vm.opponentRoundsWon)")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                    Text("局分")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !vm.firstShotHint.isEmpty {
                    Text(vm.firstShotHint)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(red: 0.60, green: 0.33, blue: 0.10))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.93, green: 0.76, blue: 0.46).opacity(0.38), in: Capsule())
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(rightName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                heartRow(vm.guestHP)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
    }

    private func heartRow(_ hp: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<ArcheryRules.startingHP, id: \.self) { i in
                Image(systemName: "heart.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(i < hp ? Color(red: 0.82, green: 0.18, blue: 0.16)
                                            : Color.black.opacity(0.15))
            }
        }
    }

    // MARK: - 等待 / 局间横幅

    private var waitingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .scaleEffect(1.3)
            Text(vm.isHostSide ? "等待对手进入对局…" : "等待主机开始…")
                .font(.headline)
            Text("双方设备都进入对局后会自动开始")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func roundBanner(_ title: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.title2.bold())
            if let sub = vm.roundBannerSubtitle {
                Text(sub)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .transition(.scale.combined(with: .opacity))
    }

    // MARK: - 结算 / 断线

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
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(36)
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
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(40)
        }
    }
}
