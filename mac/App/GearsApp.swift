import GearsKit
import SwiftUI

@main
struct GearsApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("Gears", id: "main") {
            ContentView()
                .environment(delegate.store)
                .environment(delegate.drive)
                .environment(delegate.icons)
                .frame(minWidth: 640, minHeight: 420)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("刷新", "Refresh")) { Task { await delegate.store.refresh(clearing: true) } }
                    .keyboardShortcut("r")
                    .disabled(delegate.store.isRefreshing)
                Button(L("全部更新", "Update All")) { delegate.store.updateAll() }
                    .keyboardShortcut("u")
                    .disabled(delegate.store.outdated.isEmpty)
            }
            CommandGroup(replacing: .help) {
                Link(L("Gears 网站", "Gears Website"), destination: URL(string: "https://kadaliao.github.io/gears/")!)
                Link(L("反馈问题", "Report a Problem"), destination: URL(string: "https://github.com/kadaliao/gears/issues")!)
            }
        }
    }
}

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    let store = Store()
    let drive = Drive()
    private(set) lazy var icons = Icons(folder: store.options.caches.appendingPathComponent("Icons", isDirectory: true))

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await store.refresh() }
        // A window left open for days still hears about updates.
        Task {
            while true {
                try? await Task.sleep(for: .seconds(3600))
                await store.refreshIfStale()
            }
        }
        #if DEBUG
        if let script = store.options.script { Task { await Script(delegate: self).run(script) } }
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await store.refreshIfStale() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !store.isWorking }

    /// Downloads stop, a replacement under way finishes, and no disk image stays open.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard store.isWorking else { return .terminateNow }
        Task {
            await store.cancelAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
