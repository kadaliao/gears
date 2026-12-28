import AppKit

@MainActor
public enum RunningApps {
    /// Only processes of this very copy: a build of the same app running from elsewhere is left alone.
    static func processes(of app: URL, bundleID: String) -> [NSRunningApplication] {
        let path = app.resolvingSymlinksInPath().path.lowercased()
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path.lowercased() == path
        }
    }

    public static func isRunning(_ app: InstalledApp) -> Bool {
        !processes(of: app.url, bundleID: app.bundleID).isEmpty
    }

    /// Asks the app to quit, as its own Quit command does, and waits. It is never forced: the app may be
    /// asking about unsaved work. Returns whether it was running; throws when it still is.
    static func quit(_ app: URL, bundleID: String, name: String, patience: TimeInterval = 20) async throws -> Bool {
        let processes = processes(of: app, bundleID: bundleID)
        guard !processes.isEmpty else { return false }
        for process in processes { process.terminate() }
        let deadline = Date().addingTimeInterval(patience)
        while processes.contains(where: { !$0.isTerminated }) {
            guard Date() < deadline else { throw Problem.stillRunning(name) }
            try await Task.sleep(for: .milliseconds(150))
        }
        return true
    }

    public static func open(_ app: URL, inFront: Bool) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = inFront
        configuration.addsToRecentItems = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        } catch {
            throw Problem.from(error)
        }
    }
}
