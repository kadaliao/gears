import GearsKit
import SwiftUI

struct Row: View {
    static let textEdge: CGFloat = 116

    var app: CatalogApp
    var position: Int
    var material: Look.Material
    var remove: () -> Void

    @Environment(Store.self) private var store
    @Environment(Icons.self) private var icons
    @State private var copied = false

    var body: some View {
        let status = store.status(of: app)
        let job = store.jobs[app.id]
        HStack(spacing: 0) {
            GearView(position: position, material: material, solid: solid(status, job), icon: icons[app])
                .padding(.leading, 24)
                .padding(.trailing, 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(Look.title(15))
                second(status, job)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(caption(status, job))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Look.soft)
                .multilineTextAlignment(.trailing)
                .padding(.leading, 12)
                .padding(.trailing, 12)
            action(status, job)
            more(status)
        }
        .padding(.trailing, 14)
        .frame(height: GearShape.pitch)
        .contentShape(.rect)
        .contextMenu { items(status) }
        // Each gear lies over the one above it, whose teeth reach into this row.
        .zIndex(Double(position))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.name)
    }

    private func solid(_ status: Store.Status, _ job: Store.Job?) -> Double {
        if let job { return job.progress }
        switch status {
        case .current, .outdated: return 1
        case .tool(_, let installed, _): return installed == nil ? 0 : 1
        case .available, .unavailable: return 0
        }
    }

    // MARK: Text

    @ViewBuilder
    private func second(_ status: Store.Status, _ job: Store.Job?) -> some View {
        Group {
            if let job {
                Text(text(job)).monospacedDigit()
            } else if let failure = store.failures[app.id] {
                Text(failure.errorDescription ?? "").foregroundStyle(Look.red).help(failure.errorDescription ?? "")
            } else {
                Text(app.tagline)
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Look.soft)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ job: Store.Job) -> String {
        switch job.step {
        case .waiting: L("排队中", "Waiting")
        case .working(let step): step.text
        case .removing: L("正在移到废纸篓", "Moving to the Trash")
        }
    }

    private func caption(_ status: Store.Status, _ job: Store.Job?) -> String {
        if job != nil { return "" }
        switch status {
        case .available(let download): return download.size.formatted(ByteCountFormatStyle(style: .file))
        case .current(let copy): return copy.version.description
        case .outdated(let copy, let download): return "\(copy.version) → \(download.version)"
        case .unavailable(let problem): return problem.errorDescription ?? ""
        case .tool(_, let installed?, let latest): return installed < latest ? "\(installed) → \(latest)" : installed.description
        case .tool(_, nil, _): return L("命令行工具", "Command line")
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private func action(_ status: Store.Status, _ job: Store.Job?) -> some View {
        if let job {
            Button(L("取消", "Cancel")) { store.cancel(app) }
                .buttonStyle(KeyStyle())
                .disabled(!job.canCancel)
                .accessibilityLabel(L("取消 \(app.name)", "Cancel \(app.name)"))
        } else {
            switch status {
            case .available:
                key(store.failures[app.id] == nil ? L("安装", "Install") : L("重试", "Try again")) { store.install(app) }
            case .outdated(let copy, _):
                key(store.failures[app.id] == nil ? L("更新", "Update") : L("重试", "Try again"), isMain: true) { store.install(app) }
                    .help(RunningApps.isRunning(copy) ? L("它正在运行，更新时会退出再重新打开。", "It is open now. Updating quits it and opens it again.") : "")
            case .current:
                key(L("打开", "Open")) { store.open(app) }
            case .unavailable:
                EmptyView()
            case .tool(let formula, let installed, let latest):
                if installed.map({ $0 < latest }) ?? true {
                    key(copied ? L("已复制", "Copied") : L("复制命令", "Copy command"), isMain: installed != nil) {
                        copy(Store.command(formula: formula, installed: installed))
                    }
                    .help(Store.command(formula: formula, installed: installed))
                } else {
                    // Keeps the version in line with the others.
                    Color.clear.frame(width: 76, height: 1)
                }
            }
        }
    }

    private func key(_ title: String, isMain: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(KeyStyle(isMain: isMain))
            .accessibilityLabel("\(title) \(app.name)")
    }

    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    private func more(_ status: Store.Status) -> some View {
        Menu { items(status) } label: {
            Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(Look.soft)
        .padding(.leading, 6)
        .accessibilityLabel(L("\(app.name) 的更多操作", "More for \(app.name)"))
    }

    @ViewBuilder
    private func items(_ status: Store.Status) -> some View {
        switch status {
        case .current, .outdated:
            Button(L("打开", "Open")) { store.open(app) }
            Button(L("在访达中显示", "Show in Finder")) { store.reveal(app) }
            Divider()
        default:
            EmptyView()
        }
        Link(L("介绍和更新内容", "About and what's new"), destination: app.page)
        Link(L("源代码", "Source code"), destination: app.source)
        switch status {
        case .current, .outdated:
            Divider()
            Button(L("移到废纸篓…", "Move to Trash…"), role: .destructive, action: remove).disabled(store.jobs[app.id] != nil)
        default:
            EmptyView()
        }
    }
}
