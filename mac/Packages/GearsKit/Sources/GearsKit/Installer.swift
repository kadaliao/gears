import Foundation

/// Installs an app, or replaces it with a newer version.
public struct Installer: Sendable {
    public enum Step: Sendable, Equatable {
        case downloading(received: Int64, total: Int64)
        case checking
        case replacing
    }

    public struct Target: Sendable {
        public var bundleID: String
        public var name: String
        public var download: Download
        /// The copy to replace; nil for a new install.
        public var installed: InstalledApp?

        public init(bundleID: String, name: String, download: Download, installed: InstalledApp?) {
            self.bundleID = bundleID
            self.name = name
            self.download = download
            self.installed = installed
        }
    }

    public typealias Check = @Sendable (_ app: URL, _ bundleID: String) throws -> Void

    var downloader: Downloader
    var folders: ApplicationFolders
    var machine: Machine
    var check: Check
    var patience: TimeInterval

    public init(downloader: Downloader, folders: ApplicationFolders, machine: Machine = .current, patience: TimeInterval = 20,
                check: @escaping Check = { try Signature.verify($0, bundleID: $1) }) {
        self.downloader = downloader
        self.folders = folders
        self.machine = machine
        self.patience = patience
        self.check = check
    }

    /// Returns the app that is now in place. Until the last moment nothing changes on disk but temporary
    /// files, so a failure or a cancelled install leaves the old version as it was.
    public func install(_ target: Target, report: @escaping @Sendable (Step) -> Void) async throws -> InstalledApp {
        try await install(target, quitting: true, report: report)
    }

    /// Replaces the app this code runs in, which goes on running from the old files until it is opened again.
    public func replaceMyself(_ me: InstalledApp, with download: Download, report: @escaping @Sendable (Step) -> Void) async throws -> InstalledApp {
        try await install(Target(bundleID: me.bundleID, name: "Gears", download: download, installed: me), quitting: false, report: report)
    }

    private func install(_ target: Target, quitting: Bool, report: @escaping @Sendable (Step) -> Void) async throws -> InstalledApp {
        let folder = try target.installed?.url.deletingLastPathComponent() ?? folders.destination()
        try Self.checkWritable(folder, installed: target.installed?.url)

        let total = target.download.size
        report(.downloading(received: 0, total: total))
        let image = try await downloader.fetch(target.download) { report(.downloading(received: $0, total: total)) }
        try Task.checkCancellation()

        report(.checking)
        // On the same volume as the destination, so going into place is one rename.
        let staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let staged = try await DiskImage.withContents(of: image) { try await copyApp(target.bundleID, from: $0, to: staging) }
        do {
            try inspect(staged, target: target)
        } catch {
            // It matches the catalog and is still wrong; keeping it wouldn't help.
            downloader.discard(target.download)
            throw error
        }
        try Task.checkCancellation()

        // From here on there's no way back halfway: quit, swap, open again.
        report(.replacing)
        var placed = folder.appendingPathComponent(staged.lastPathComponent, isDirectory: true)
        if let installed = target.installed {
            // Whatever the person renamed it to stays its name.
            placed = installed.url
            let wasRunning = quitting
                ? try await RunningApps.quit(installed.url, bundleID: target.bundleID, name: target.name, patience: patience)
                : false
            do {
                try Self.swap(staged, with: placed)
            } catch {
                if wasRunning { try? await RunningApps.open(placed, inFront: false) }
                throw error
            }
            Self.register(placed)
            if wasRunning { try? await RunningApps.open(placed, inFront: false) }
        } else {
            try Self.place(staged, at: placed)
            Self.register(placed)
        }
        downloader.discard(target.download)
        return InstalledApp(url: placed, bundleID: target.bundleID, version: target.download.version)
    }

    // MARK: What is in the download

    private func copyApp(_ bundleID: String, from volume: URL, to staging: URL) async throws -> URL {
        let names = try FileManager.default.contentsOfDirectory(atPath: volume.path).filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }
        for name in names {
            let app = volume.appendingPathComponent(name, isDirectory: true)
            let kind = try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard kind.isDirectory == true, kind.isSymbolicLink != true, AppInfo(of: app)?.bundleID == bundleID else { continue }
            let copy = staging.appendingPathComponent(name, isDirectory: true)
            let ditto = try await Shell.run("/usr/bin/ditto", [app.path, copy.path], timeout: 600)
            guard ditto.status == 0 else { throw Problem.fileSystem(ditto.lastErrorLine) }
            return copy
        }
        throw Problem.noApp
    }

    /// Looks at the copy that will be installed, not at the one in the disk image.
    func inspect(_ app: URL, target: Target) throws {
        guard let info = AppInfo(of: app), info.bundleID == target.bundleID else { throw Problem.noApp }
        guard let version = info.version, version == target.download.version else {
            throw Problem.wrongApp("\(target.name) \(info.version?.description ?? "?")")
        }
        try check(app, target.bundleID)
        if let minimum = info.minimumSystem, machine.system < minimum { throw Problem.needsSystem(minimum) }
        if !machine.isAppleSilicon, let architectures = Bundle(url: app)?.executableArchitectures,
           !architectures.contains(NSNumber(value: NSBundleExecutableArchitectureX86_64)) {
            throw Problem.needsAppleSilicon
        }
    }

    // MARK: Going into place

    static func checkWritable(_ folder: URL, installed: URL?) throws {
        // An app opened straight from a disk image or the Downloads folder runs from a read-only copy.
        if let installed, installed.path.contains("/AppTranslocation/") { throw Problem.notWritable(installed.path) }
        guard access(folder.path, W_OK) == 0 else { throw Problem.notWritable(folder.path) }
        if let installed, access(installed.path, W_OK) != 0 { throw Problem.notWritable(installed.path) }
    }

    /// The two trade places in one rename, so there is a complete app at every moment. The old one is deleted.
    static func swap(_ new: URL, with old: URL) throws {
        guard renamex_np(new.path, old.path, UInt32(RENAME_SWAP)) == 0 else {
            throw failure(errno, L("没能替换 \(old.path)", "Couldn't replace \(old.path)"))
        }
        try? FileManager.default.removeItem(at: new)
    }

    /// Never over something that is already there.
    static func place(_ new: URL, at destination: URL) throws {
        guard renamex_np(new.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw Problem.inTheWay(destination.path) }
            throw failure(errno, L("没能放进 \(destination.path)", "Couldn't put the app at \(destination.path)"))
        }
    }

    private static func failure(_ code: Int32, _ what: String) -> Problem {
        code == ENOSPC ? .noSpace : .fileSystem("\(what)\(L("：", ": "))\(String(cString: strerror(code)))")
    }

    static func register(_ app: URL) {
        LSRegisterURL(app as CFURL, true)
    }
}
