import Foundation
import SwiftUI

/// 一个 .representation 快照的界面模型。
struct GlassFileInfo: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let keyCount: Int
    let glassOn: Int
    let locked: Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var connected = false
    @Published var directory = ""
    @Published var files: [GlassFileInfo] = []
    @Published var glassOn = 0
    @Published var total = 0
    @Published var locked = false
    @Published var running = false
    @Published var busy = false
    @Published var hasBackup = false
    @Published var log = ""
    @Published var lockAfterWrite = true

    let allKeys: [String] = XHSConfigStore.profileKeys()

    init() {
        total = allKeys.count
        appendLine("小红书液态玻璃开关 · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        appendLine("目标：com.xingin.discover（configCenter 配置快照）")
        appendLine("内置开关 \(total) 个")
    }

    // MARK: - 日志

    func appendLine(_ text: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log += "[\(stamp)] \(text)\n"
    }

    func clearLog() { log = "" }

    private func appendSection(_ title: String, _ body: String) {
        appendLine("— \(title) —")
        log += body.hasSuffix("\n") ? body : body + "\n"
    }

    // MARK: - 刷新

    func refresh() async {
        busy = true
        defer { busy = false }

        running = XHSConfigStore.isRunning()

        var diag: NSString?
        let dirs = XHSConfigDirectory(&diag)
        if let d = diag as String?, !d.isEmpty {
            appendSection("容器定位", d)
        }

        guard let first = dirs.first else {
            connected = false
            directory = ""
            files = []
            glassOn = 0
            appendLine("未找到小红书容器 —— 确认已安装并至少启动过一次")
            return
        }

        connected = true
        directory = first
        appendLine("配置目录：\(first)")

        let list = XHSConfigStore.files(in: first)
        appendLine("扫描到 \(list.count) 个 .representation 快照")
        files = list.map {
            GlassFileInfo(name: $0.name, path: $0.path,
                          keyCount: $0.keyCount, glassOn: $0.glassOnCount, locked: $0.locked)
        }
        glassOn = files.map(\.glassOn).max() ?? 0
        locked = XHSConfigLocked(first)
        hasBackup = files.first.map { XHSConfigStore.hasBackup(forPath: $0.path) } ?? false

        for f in files {
            appendLine("\(f.name)：\(f.keyCount) 条，玻璃开关 \(f.glassOn)/\(total)\(f.locked ? "，已锁" : "")")
        }
        appendLine(running ? "⚠️ 小红书正在运行，写入前请先上滑退出" : "小红书未运行，可以写入")
    }

    // MARK: - 开关

    func enable() async {
        guard connected, !busy else { return }
        if running {
            appendLine("❌ 小红书正在运行，请先从后台退出")
            return
        }
        busy = true
        defer { busy = false }

        if files.isEmpty {
            appendLine("❌ 没有找到 .representation 快照，无法写入")
            return
        }
        let booleans = XHSConfigStore.profileBooleans()
        var okCount = 0
        for f in files {
            let r = XHSConfigStore.applyBooleans(booleans, toPath: f.path, locked: lockAfterWrite)
            appendLine(r.ok ? "✅ \(f.name)：\(r.message)" : "❌ \(f.name)：\(r.message)")
            if r.ok { okCount += 1 }
        }
        if okCount > 0 {
            appendLine("完成。冷启动小红书后生效（需要 iOS 26+）。")
        }
        await refresh()
    }

    func disable() async {
        guard connected, !busy else { return }
        if running {
            appendLine("❌ 小红书正在运行，请先从后台退出")
            return
        }
        busy = true
        defer { busy = false }

        if files.isEmpty {
            appendLine("❌ 没有找到 .representation 快照")
            return
        }
        for f in files {
            let r = XHSConfigStore.disableAll(inPath: f.path, locked: lockAfterWrite)
            appendLine(r.ok ? "✅ \(f.name)：\(r.message)" : "❌ \(f.name)：\(r.message)")
        }
        await refresh()
    }

    func restore() async {
        guard connected, !busy else { return }
        if running {
            appendLine("❌ 小红书正在运行，请先从后台退出")
            return
        }
        busy = true
        defer { busy = false }

        for f in files where XHSConfigStore.hasBackup(forPath: f.path) {
            let r = XHSConfigStore.restoreBackup(forPath: f.path)
            appendLine(r.ok ? "✅ \(f.name)：\(r.message)" : "❌ \(f.name)：\(r.message)")
        }
        await refresh()
    }

    func toggleLock() async {
        guard connected else { return }
        let want = !locked
        let ok = XHSSetConfigLocked(directory, want)
        appendLine(ok ? (want ? "已加锁：小红书启动后无法覆盖配置" : "已解锁：恢复正常同步")
                      : "操作失败")
        locked = want
        await refresh()
    }

    func diagnostics() -> String {
        XHSConfigStore.diagnostics(forDirectory: directory)
    }
}
