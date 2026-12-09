import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    statusCard
                    actionCard
                    if !model.files.isEmpty { filesCard }
                    logCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("小红书玻璃开关")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.busy)
                }
            }
            .task { await model.refresh() }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 状态

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.connected ? Color.green : Color.secondary)
                    .frame(width: 9, height: 9)
                Text(model.connected ? "已连接 · com.xingin.discover" : "未连接")
                    .font(.headline)
                Spacer()
                if model.running {
                    Label("运行中", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if model.connected {
                HStack(spacing: 18) {
                    metric("\(model.glassOn)/\(model.total)", "玻璃开关")
                    metric("\(model.files.first?.keyCount ?? 0)", "配置条目")
                    metric(model.locked ? "已锁" : "未锁", "缓存")
                }
                if model.running {
                    Text("小红书正在运行，写入前请从后台完全退出，否则会被内存数据覆盖。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Text("需要 iOS 26+ 才可能有液态玻璃渲染；17.x 上开关会写入但看不到效果。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: - 操作

    private var actionCard: some View {
        VStack(spacing: 12) {
            Button {
                Task { await model.enable() }
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Text("开启液态玻璃").fontWeight(.semibold)
                    Spacer()
                    if model.busy { ProgressView().tint(.white) }
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.connected || model.busy)

            HStack(spacing: 10) {
                Button {
                    Task { await model.disable() }
                } label: {
                    Label("关闭", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.connected || model.busy)

                Button {
                    Task { await model.restore() }
                } label: {
                    Label("还原备份", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.connected || model.busy || !model.hasBackup)
            }

            Divider()

            Toggle(isOn: $model.lockAfterWrite) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("写入后锁定配置")
                    Text("加 UF_IMMUTABLE，阻止小红书启动时覆盖")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            Button {
                Task { await model.toggleLock() }
            } label: {
                Label(model.locked ? "解锁配置缓存" : "锁定配置缓存",
                      systemImage: model.locked ? "lock.open" : "lock")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!model.connected || model.busy)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 文件

    private var filesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("配置快照").font(.subheadline.weight(.semibold))
            ForEach(model.files) { file in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(file.name).font(.caption).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if file.locked {
                            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    Text("\(file.keyCount) 条 · 玻璃 \(file.glassOn)/\(model.total)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 日志

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("诊断日志").font(.subheadline.weight(.semibold))
                Spacer()
                Button("清空") { model.clearLog() }
                    .font(.caption)
            }
            ScrollView {
                Text(model.log.isEmpty ? "（暂无）" : model.log)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 260)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

#Preview {
    ContentView()
}
