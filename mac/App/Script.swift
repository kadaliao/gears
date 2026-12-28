#if DEBUG
import GearsKit
import SwiftUI

/// Drives a debug build for tests and screenshots: `install exit; wait; shot /tmp/a.png; quit`.
@MainActor
struct Script {
    var delegate: Delegate

    func run(_ script: String) async {
        let store = delegate.store
        try? await Task.sleep(for: .milliseconds(600))
        for line in script.split(separator: ";") {
            let words = line.split(separator: " ").map(String.init)
            guard let verb = words.first else { continue }
            let app = words.count > 1 ? store.catalog?.apps.first { $0.id == words[1] } : nil
            switch verb {
            case "loaded":
                while store.isRefreshing || (store.catalog == nil && store.problem == nil) { await pause(100) }
                await delegate.icons.load(store.catalog?.apps ?? [])
            case "install": app.map(store.install)
            case "self-update": store.selfUpdate.install()
            case "update-all": store.updateAll()
            case "cancel": app.map(store.cancel)
            case "uninstall": app.map(store.uninstall)
            case "open": app.map(store.open)
            case "wait": while store.isWorking { await pause(50) }
            case "pause": await pause(Int(words[1]) ?? 0)
            case "size": NSApp.windows.first?.setContentSize(NSSize(width: Double(words[1])!, height: Double(words[2])!))
            case "scroll":
                let clip = scroller()?.contentView
                clip?.scroll(to: NSPoint(x: 0, y: Double(words[1])!))
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "click": await click(Double(words[1])!, Double(words[2])!)
            case "pose":
                switch words[2] {
                case "waiting": store.pose(words[1], .waiting)
                case "failed": store.pose(words[1], nil, failure: .checksum)
                case "replacing": store.pose(words[1], .working(.replacing))
                default: store.pose(words[1], .working(.downloading(received: Int64(Double(words[2])! * 68e6), total: 68_000_000)))
                }
            case "shot": shot(words[1])
            case "cpu":
                // Seconds of processor time spent during so many seconds.
                let before = clock()
                await pause(Int(words[1])! * 1000)
                print("cpu", Double(clock() - before) / Double(CLOCKS_PER_SEC) / Double(words[1])!)
                fflush(stdout)
            case "angles": angles()
            case "say": print(report()); fflush(stdout)
            case "quit": NSApp.quitFromRunLoop()
            default: print("unknown: \(verb)")
            }
        }
    }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private func scroller() -> NSScrollView? {
        func find(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first }
        return NSApp.windows.first?.contentView.flatMap(find)
    }

    /// A real mouse click, in points from the window's top left corner.
    private func click(_ x: Double, _ y: Double) async {
        guard let window = NSApp.windows.first, let height = window.contentView?.bounds.height else { return }
        // The first click on a window in the background only brings it forward.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let point = NSPoint(x: x, y: height - y)
        print("click", x, y, "key:", window.isKeyWindow, "active:", NSApp.isActive, "hit:", window.contentView?.superview?.hitTest(point).map { "\(type(of: $0))" } ?? "-")
        for type in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0)
                .map(window.sendEvent)
            await pause(80)
        }
    }

    /// The angle of every gear as it is on screen now, and how far neighbours are from meshing, in degrees.
    private func angles() {
        func find(_ view: NSView) -> [NSView] { (String(describing: type(of: view)).contains("GearNSView") ? [view] : []) + view.subviews.flatMap(find) }
        let pitch = 360.0 / Double(GearShape.teeth)
        let angles = find(NSApp.windows[0].contentView!).compactMap { view -> Double? in
            let layers = (view.layer?.sublayers ?? []).flatMap { [$0] + ($0.sublayers ?? []) }.compactMap { $0 as? CAShapeLayer }
            return layers.first { $0.lineDashPattern != nil }?.presentation()?.value(forKeyPath: "transform.rotation.z").flatMap { $0 as? Double }.map { $0 * 180 / .pi }
        }
        let first = angles.first ?? 0
        let worst = angles.map { angle -> Double in
            let same = remainder(angle - first, pitch), opposite = remainder(angle + first - pitch / 2, pitch)
            return min(abs(same), abs(opposite))
        }.max() ?? -1
        print("gears \(angles.count), first at \(first.rounded()), worst mesh error \(worst)")
        fflush(stdout)
    }

    private func shot(_ path: String) {
        guard let view = NSApp.windows.first?.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func report() -> String {
        let store = delegate.store
        return (store.catalog?.apps ?? []).map { app in
            let state: String = switch store.status(of: app) {
            case .available(let download): "available \(download.version)"
            case .current(let copy): "current \(copy.version)"
            case .outdated(let copy, let download): "outdated \(copy.version) \(download.version)"
            case .unavailable(let problem): "unavailable \(problem)"
            case .tool(_, let installed, let latest): "tool \(installed?.description ?? "-") \(latest)"
            }
            return "\(app.id): \(state)" + (store.failures[app.id].map { " FAILED \($0)" } ?? "")
        }.joined(separator: "\n")
    }
}
#endif
