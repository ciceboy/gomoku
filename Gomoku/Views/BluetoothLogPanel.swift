import SwiftUI
import UIKit

/// 蓝牙连接日志按钮：放在蓝牙大厅与蓝牙对局页头部，点开可展开日志面板
struct BluetoothLogButton: View {
    enum Style {
        case icon
        case pill
    }

    var style: Style = .icon
    @ObservedObject private var store = BluetoothLogStore.shared
    @State private var showPanel = false

    var body: some View {
        Button {
            showPanel = true
        } label: {
            switch style {
            case .icon:
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .contentShape(Circle())
            case .pill:
                Label("连接日志", systemImage: "doc.text.magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPanel) {
            BluetoothLogPanel()
        }
    }
}

/// 可展开的连接日志面板：显示本机角色/连接状态、消息收发统计与最近 30 条带时间戳的事件
struct BluetoothLogPanel: View {
    @ObservedObject private var store = BluetoothLogStore.shared
    @ObservedObject private var service = BluetoothService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var connectionText: String {
        if service.isConnected { return "已连接" }
        if service.isConnecting { return "连接中" }
        return "未连接"
    }

    private var statusLine: String {
        var parts = [service.gameKind.displayName, service.isHost ? "主机" : "客户端", connectionText]
        if let peer = service.peerName {
            parts.append("对手：\(peer)")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(statusLine)
                        .font(.caption.weight(.semibold))
                    Text("发送：\(store.sentSummary)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("接收：\(store.receivedSummary)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

                if store.entries.isEmpty {
                    Spacer()
                    Text("暂无日志\n先在房间页点「创建房间」或「加入附近房间」")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(store.entries) { entry in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(store.formatted(entry.time))
                                        .foregroundStyle(.secondary)
                                    Text(entry.text)
                                    if entry.repeatCount > 1 {
                                        Text("×\(entry.repeatCount)")
                                            .foregroundStyle(.orange)
                                    }
                                }
                                .font(.system(size: 11, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = store.copyText()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制全部", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.entries.isEmpty)

                    Button(role: .destructive) {
                        store.clear()
                    } label: {
                        Label("清空", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.entries.isEmpty)

                    Spacer()
                }
            }
            .padding(14)
            .navigationTitle("蓝牙连接日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}
