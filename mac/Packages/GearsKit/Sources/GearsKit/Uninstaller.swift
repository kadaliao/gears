import Foundation

public struct Uninstaller: Sendable {
    var homebrew: Homebrew?
    var patience: TimeInterval

    public init(homebrew: Homebrew?, patience: TimeInterval = 20) {
        self.homebrew = homebrew
        self.patience = patience
    }

    public func isFromHomebrew(cask: String?) -> Bool {
        cask.map { homebrew?.hasCask($0) ?? false } ?? false
    }

    /// Moves the app to the Trash. Its settings and data stay, so installing it again picks up where it was.
    /// Returns where in the Trash it is.
    @discardableResult
    public func uninstall(_ app: InstalledApp, name: String, cask: String?) async throws -> URL? {
        guard AppInfo(of: app.url)?.bundleID == app.bundleID else { throw Problem.noApp }
        _ = try await RunningApps.quit(app.url, bundleID: app.bundleID, name: name, patience: patience)
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: app.url, resultingItemURL: &trashed)
        } catch {
            throw Problem.notWritable(app.url.path)
        }
        if let cask, let homebrew, homebrew.hasCask(cask) { try await homebrew.forget(cask: cask) }
        return trashed as URL?
    }
}
