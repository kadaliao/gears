import GearsKit
import SwiftUI

struct ContentView: View {
    @Environment(Store.self) private var store
    @Environment(Drive.self) private var drive
    @Environment(Icons.self) private var icons
    @State private var removing: CatalogApp?

    var body: some View {
        VStack(spacing: 0) {
            Header()
            if store.selfUpdate.phase != .none { SelfUpdateBar(update: store.selfUpdate) }
            if let catalog = store.catalog {
                list(catalog)
            } else {
                Empty()
            }
        }
        .background(Look.page)
        .foregroundStyle(Look.ink)
        .ignoresSafeArea(edges: .top)
        .onChange(of: store.isWorking, initial: true) { drive.power(store.isWorking) }
        .task(id: store.catalog?.apps) { await icons.load(store.catalog?.apps ?? []) }
        .alert(L("把 \(removing?.name ?? "") 移到废纸篓？", "Move \(removing?.name ?? "") to the Trash?"),
               isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, presenting: removing) { app in
            Button(L("移到废纸篓", "Move to Trash"), role: .destructive) { store.uninstall(app) }
            Button(L("取消", "Cancel"), role: .cancel) {}
        } message: { app in
            Text(L("设置和数据会留着，以后重新安装还能接着用。", "Its settings and data stay, so you can pick up where you left off if you install it again.")
                + (store.isFromHomebrew(app)
                    ? L("它是用 Homebrew 装的，Homebrew 里的记录和它带的命令也会一起清掉。", " It came from Homebrew, so its record there and any commands it added go too.")
                    : ""))
        }
    }

    private func list(_ catalog: Catalog) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(catalog.groups.enumerated()), id: \.element.id) { index, group in
                    let before = catalog.groups[..<index].reduce(0) { $0 + store.apps(in: $1).count }
                    Text(group.title)
                        .font(Look.title(16))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.leading, Row.textEdge)
                        .padding(.top, index == 0 ? 20 : 30)
                        .padding(.bottom, 10)
                    ForEach(Array(store.apps(in: group).enumerated()), id: \.element.id) { position, app in
                        Row(app: app, position: position, material: Look.material(before + position)) { removing = app }
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }
}

private struct Header: View {
    @Environment(Store.self) private var store

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Gears").font(Look.title(26, weight: 750, width: 122))
                    .accessibilityAddTraits(.isHeader)
                Text(summary).font(.system(size: 13)).lineLimit(2)
            }
            Spacer(minLength: 16)
            if store.outdated.count > 1, !store.isWorking {
                Button(L("全部更新", "Update all")) { store.updateAll() }.buttonStyle(KeyStyle(isMain: true))
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .padding(.top, 38)
        .padding(.bottom, 16)
        .foregroundStyle(Look.fieldInk)
        .background(Look.field)
    }

    private var summary: String {
        guard store.catalog != nil else { return store.isRefreshing ? L("正在取应用列表…", "Getting the list of apps…") : "" }
        if let problem = store.problem {
            let day = store.fetched.map { $0.formatted(.dateTime.month().day().hour().minute()) } ?? ""
            return L("列表是 \(day) 的。", "This list is from \(day). ") + (problem.errorDescription ?? "")
        }
        if store.isWorking { return L("还有 \(store.jobs.count) 个在进行", "\(store.jobs.count) in progress") }
        let count = store.outdated.count
        if count > 0 { return L("\(count) 个可以更新", count == 1 ? "1 update" : "\(count) updates") }
        if store.installed.isEmpty { return L("挑几个装上试试", "Pick a few to try") }
        return L("装了的都是最新版", "Everything you have is up to date")
    }
}

private struct SelfUpdateBar: View {
    var update: SelfUpdate

    var body: some View {
        HStack {
            Text(text).font(.system(size: 13)).lineLimit(2)
            Spacer()
            switch update.phase {
            case .offered: Button(L("更新并重新打开", "Update and reopen")) { update.install() }.buttonStyle(KeyStyle(isMain: true))
            case .failed: Button(L("重试", "Try again")) { update.install() }.buttonStyle(KeyStyle())
            case .working, .none: EmptyView()
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .padding(.vertical, 10)
        .background(Look.hover)
        .overlay(alignment: .bottom) { Look.line.frame(height: 1) }
    }

    private var text: String {
        switch update.phase {
        case .none: ""
        case .offered(let download): L("Gears \(download.version) 出来了。", "Gears \(download.version.description) is out.")
        case .working(let step): step.text
        case .failed(_, let problem): problem.errorDescription ?? ""
        }
    }
}

private struct Empty: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            if let problem = store.problem {
                Text(L("没拿到应用列表", "The list of apps didn't load")).font(Look.title(18))
                Text(problem.errorDescription ?? "").foregroundStyle(Look.soft).multilineTextAlignment(.center)
                Button(L("重试", "Try again")) { Task { await store.refresh() } }.buttonStyle(KeyStyle(isMain: true))
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: 360, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}

extension Installer.Step {
    var text: String {
        switch self {
        case .downloading(let received, let total):
            let style = ByteCountFormatStyle(style: .file)
            return L("正在下载 \(received.formatted(style)) / \(total.formatted(style))", "Downloading \(received.formatted(style)) of \(total.formatted(style))")
        case .checking: return L("正在核对签名", "Checking the signature")
        case .replacing: return L("正在放进“应用程序”", "Moving into Applications")
        }
    }
}
