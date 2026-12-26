import Foundation
import Combine

/// 一条蓝牙连接日志
struct BluetoothLogEntry: Identifiable, Equatable {
    let id: Int
    let time: Date
    let text: String
    /// 连续重复次数（短时间内同一事件反复出现时合并成一条）
    let repeatCount: Int
}

/// 蓝牙连接日志存储：保留最近 30 条，带毫秒时间戳，并统计消息收发的类型与条数。
/// 大厅页与对局页的「连接日志」面板直接订阅它；不落盘，退出 App 即清空。
final class BluetoothLogStore: ObservableObject {
    static let shared = BluetoothLogStore()

    /// 最多保留的日志条数
    static let maxEntries = 30
    /// 同一事件在该时间窗口内再次出现时合并为一条（避免 ready 每 0.8 秒重发刷屏）
    private static let mergeWindow: TimeInterval = 1.5

    /// 最新一条在最前
    @Published private(set) var entries: [BluetoothLogEntry] = []
    @Published private(set) var sentCounts: [String: Int] = [:]
    @Published private(set) var receivedCounts: [String: Int] = [:]

    private var nextID = 0
    private var lastTime: Date = .distantPast

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// 记录一条事件（可在任意线程调用）
    func record(_ text: String, at date: Date = Date()) {
        let work = { self.append(text: text, at: date) }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func append(text: String, at date: Date) {
        if let first = entries.first,
           first.text == text,
           date.timeIntervalSince(lastTime) < Self.mergeWindow,
           date.timeIntervalSince(lastTime) >= 0 {
            entries[0] = BluetoothLogEntry(id: first.id,
                                           time: first.time,
                                           text: text,
                                           repeatCount: first.repeatCount + 1)
            lastTime = date
            return
        }
        let entry = BluetoothLogEntry(id: nextID, time: date, text: text, repeatCount: 1)
        nextID += 1
        entries.insert(entry, at: 0)
        if entries.count > Self.maxEntries {
            entries.removeLast(entries.count - Self.maxEntries)
        }
        lastTime = date
    }

    /// 记录一条发出的消息：日志 + 发送类型计数
    func recordSent(_ name: String, bytes: Int) {
        bump(name, sent: true)
        record("发 \(name)（\(bytes) 字节）")
    }

    /// 记录一条收到的消息：日志 + 接收类型计数
    func recordReceived(_ name: String, bytes: Int) {
        bump(name, sent: false)
        record("收 \(name)（\(bytes) 字节）")
    }

    private func bump(_ name: String, sent: Bool) {
        let work = {
            if sent {
                self.sentCounts[name, default: 0] += 1
            } else {
                self.receivedCounts[name, default: 0] += 1
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    var sentSummary: String { Self.summary(from: sentCounts) }
    var receivedSummary: String { Self.summary(from: receivedCounts) }

    private static func summary(from counts: [String: Int]) -> String {
        guard !counts.isEmpty else { return "无" }
        return counts
            .sorted { a, b in
                if a.value != b.value { return a.value > b.value }
                return a.key < b.key
            }
            .map { "\($0.key)×\($0.value)" }
            .joined(separator: "、")
    }

    /// 清空日志与计数
    func clear() {
        let work = {
            self.entries = []
            self.sentCounts = [:]
            self.receivedCounts = [:]
            self.lastTime = .distantPast
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func formatted(_ date: Date) -> String {
        Self.formatter.string(from: date)
    }

    /// 按时间正序导出全部日志（含收发统计），供「复制全部」粘到聊天里排查
    func copyText() -> String {
        var lines: [String] = []
        lines.append("发送：\(sentSummary)")
        lines.append("接收：\(receivedSummary)")
        lines.append("---- 最近 \(entries.count) 条（时间正序）----")
        for entry in entries.reversed() {
            let suffix = entry.repeatCount > 1 ? " ×\(entry.repeatCount)" : ""
            lines.append("[\(formatted(entry.time))] \(entry.text)\(suffix)")
        }
        return lines.joined(separator: "\n")
    }
}
