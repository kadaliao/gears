import Foundation

public struct InstalledApp: Hashable, Sendable {
    public var url: URL
    public var bundleID: String
    public var version: Version

    public init(url: URL, bundleID: String, version: Version) {
        self.url = url
        self.bundleID = bundleID
        self.version = version
    }
}

/// The folders apps are kept in. Copies elsewhere, such as build folders and disk images, don't count.
public struct ApplicationFolders: Sendable {
    /// In order of preference.
    public var folders: [URL]

    public init(_ folders: [URL]) { self.folders = folders }

    public static let standard = ApplicationFolders([
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
    ])

    /// Finds the apps with these bundle ids, also one folder down. The first folder wins.
    public func scan(for bundleIDs: Set<String>) -> [String: InstalledApp] {
        var found: [String: InstalledApp] = [:]
        for folder in folders {
            for app in Self.apps(in: folder, depth: 1) {
                guard let info = AppInfo(of: app), bundleIDs.contains(info.bundleID), found[info.bundleID] == nil,
                      let version = info.version
                else { continue }
                found[info.bundleID] = InstalledApp(url: app, bundleID: info.bundleID, version: version)
            }
        }
        return found
    }

    private static func apps(in folder: URL, depth: Int) -> [URL] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        var apps: [URL] = []
        var subfolders: [URL] = []
        for name in names where !name.hasPrefix(".") {
            let url = folder.appendingPathComponent(name, isDirectory: true)
            if name.hasSuffix(".app") { apps.append(url) } else if url.pathExtension.isEmpty { subfolders.append(url) }
        }
        return depth == 0 ? apps : apps + subfolders.flatMap { Self.apps(in: $0, depth: depth - 1) }
    }

    /// Where a new app goes: /Applications, or the person's own folder when they can't write there.
    public func destination() throws -> URL {
        for folder in folders where access(folder.path, W_OK) == 0 { return folder }
        guard let last = folders.last else { throw Problem.notWritable("/Applications") }
        do {
            try FileManager.default.createDirectory(at: last, withIntermediateDirectories: true)
        } catch {
            throw Problem.notWritable(last.path)
        }
        return last
    }
}

/// Read from the file, not through `Bundle`, which keeps what it read first.
struct AppInfo {
    var bundleID: String
    var version: Version?
    var minimumSystem: Version?
    var executable: String?

    init?(of app: URL) {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let id = info["CFBundleIdentifier"] as? String
        else { return nil }
        bundleID = id
        version = (info["CFBundleShortVersionString"] as? String).flatMap(Version.init)
        minimumSystem = (info["LSMinimumSystemVersion"] as? String).flatMap(Version.init)
        executable = info["CFBundleExecutable"] as? String
    }
}
