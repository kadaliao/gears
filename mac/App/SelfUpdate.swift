import AppKit
import GearsKit
import Observation

extension NSApplication {
    /// Quits from the run loop, not from the task that asks. Quitting waits for installs under way, and those
    /// need the main queue, which a task calling `terminate` would hold on to: neither would ever finish.
    func quitFromRunLoop() {
        perform(#selector(terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
    }
}

/// Keeps Gears itself up to date, with the same checks as every other app.
@MainActor
@Observable
final class SelfUpdate {
    enum Phase: Equatable {
        case none
        case offered(Download)
        case working(Installer.Step)
        case failed(Download, Problem)
    }

    private(set) var phase: Phase = .none
    private let downloader: Downloader
    private let options: Options
    private let bundle = Bundle.main.bundleURL

    init(downloader: Downloader, options: Options) {
        self.downloader = downloader
        self.options = options
    }

    func offer(_ download: Download?) {
        guard let download, let version = Options.version, download.version > version else { return }
        if case .working = phase { return }
        guard options.canUpdateItself else { return }
        phase = .offered(download)
    }

    func install() {
        let download: Download
        switch phase {
        case .offered(let offered), .failed(let offered, _): download = offered
        default: return
        }
        guard let version = Options.version else { return }
        phase = .working(.downloading(received: 0, total: download.size))
        Task {
            let (steps, feed) = AsyncStream.makeStream(of: Installer.Step.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task { for await step in steps { phase = .working(step) } }
            let installer = Installer(downloader: downloader, folders: ApplicationFolders([bundle.deletingLastPathComponent()]),
                                      check: options.check)
            let me = InstalledApp(url: bundle, bundleID: Options.bundleID, version: version)
            do {
                _ = try await installer.replaceMyself(me, with: download) { feed.yield($0) }
                feed.finish()
                await watcher.value
                try Self.reopen(bundle)
                NSApp.quitFromRunLoop()
            } catch {
                feed.finish()
                await watcher.value
                phase = .failed(download, .from(error))
            }
        }
    }

    /// Opens the new version once this process has gone.
    private static func reopen(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", #"i=0; while /bin/kill -0 "$1" 2>/dev/null && [ $i -lt 300 ]; do /bin/sleep 0.1; i=$((i+1)); done; exec /usr/bin/open "$2""#,
            "gears-reopen", String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try process.run()
    }
}
