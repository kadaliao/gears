import AppKit
import GearsKit
import Observation

/// What the window shows and does.
@MainActor
@Observable
final class Store {
    enum Status: Equatable {
        case available(Download)
        case current(InstalledApp)
        case outdated(InstalledApp, Download)
        case unavailable(Problem)
        /// Homebrew looks after these; Gears says what is there and gives the command.
        case tool(formula: String, installed: Version?, latest: Version)
    }

    struct Job {
        enum Step: Equatable {
            case waiting
            case working(Installer.Step)
            case removing
        }

        var step: Step
        var task: Task<Void, Never>?

        /// Once the app is being replaced or removed, it's better to finish.
        var canCancel: Bool {
            switch step {
            case .waiting, .working(.downloading), .working(.checking): true
            case .working(.replacing), .removing: false
            }
        }

        /// How much of the gear is filled in, from 0 to 1.
        var progress: Double {
            switch step {
            case .waiting, .removing: 0
            case .working(.downloading(let received, let total)): total > 0 ? min(1, Double(received) / Double(total)) : 0
            case .working: 1
            }
        }
    }

    private(set) var catalog: Catalog?
    /// When the list was last fetched. The one on screen may be older than the last attempt.
    private(set) var fetched: Date?
    private(set) var problem: Problem?
    private(set) var isRefreshing = false
    private(set) var installed: [String: InstalledApp] = [:]
    private(set) var tools: [String: Version] = [:]
    private(set) var jobs: [CatalogApp.ID: Job] = [:]
    private(set) var failures: [CatalogApp.ID: Problem] = [:]

    let options: Options
    let selfUpdate: SelfUpdate
    private let source: CatalogSource
    private let installer: Installer
    private let uninstaller: Uninstaller
    private let machine = Machine.current
    private var queue: [CatalogApp.ID] = []
    private var lastAttempt = Date.distantPast
    private static let atOnce = 3

    init(options: Options = .current) {
        self.options = options
        source = CatalogSource(url: options.catalog, folder: options.support)
        let downloader = Downloader(folder: options.caches.appendingPathComponent("Downloads", isDirectory: true))
        installer = Installer(downloader: downloader, folders: options.applications, check: options.check)
        uninstaller = Uninstaller(homebrew: options.homebrew)
        selfUpdate = SelfUpdate(downloader: downloader, options: options)
        if let saved = source.saved() {
            catalog = saved.catalog
            fetched = saved.date
        }
        rescan()
    }

    // MARK: The list

    func apps(in group: Catalog.Group) -> [CatalogApp] {
        catalog?.apps.filter { $0.group == group.id } ?? []
    }

    func status(of app: CatalogApp) -> Status {
        switch app.kind {
        case .commandLine(let formula, let version):
            return .tool(formula: formula, installed: tools[formula], latest: version)
        case .app(let bundleID, _, _):
            let download = app.download(for: machine)
            guard let copy = installed[bundleID] else {
                switch download {
                case .success(let download): return .available(download)
                case .failure(let problem): return .unavailable(problem)
                case nil: return .unavailable(.noApp)
                }
            }
            // An app that updated itself can be ahead of the catalog. That isn't a reason to go back.
            if case .success(let download) = download, copy.version < download.version { return .outdated(copy, download) }
            return .current(copy)
        }
    }

    var outdated: [CatalogApp] {
        catalog?.apps.filter { if case .outdated = status(of: $0) { true } else { false } } ?? []
    }

    var isWorking: Bool { !jobs.isEmpty }

    /// `clearing` also takes old error messages off the list, for when the person asks for a fresh look.
    func refresh(clearing: Bool = false) async {
        if clearing { failures = [:] }
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        lastAttempt = Date()
        rescan()
        do {
            let fresh = try await source.fetch()
            catalog = fresh
            fetched = Date()
            problem = nil
            rescan()
            selfUpdate.offer(fresh.client)
        } catch is CancellationError {
        } catch {
            problem = .from(error)
            if problem == .clientTooOld { selfUpdate.offer(await source.fetchClient()) }
        }
    }

    /// When the window comes to the front: look at the disk every time, at the network now and then.
    func refreshIfStale() async {
        rescan()
        if Date().timeIntervalSince(lastAttempt) > 10 * 60 { await refresh() }
    }

    func rescan() {
        guard let catalog else { return }
        var bundleIDs: Set<String> = []
        var tools: [String: Version] = [:]
        for app in catalog.apps {
            switch app.kind {
            case .app(let bundleID, _, _): bundleIDs.insert(bundleID)
            case .commandLine(let formula, _): tools[formula] = options.homebrew?.version(ofFormula: formula)
            }
        }
        installed = options.applications.scan(for: bundleIDs)
        self.tools = tools
    }

    // MARK: Installing and updating

    /// Installs the app, or updates it when it is already here.
    func install(_ app: CatalogApp) {
        guard jobs[app.id] == nil else { return }
        switch status(of: app) {
        case .available, .outdated: break
        default: return
        }
        failures[app.id] = nil
        jobs[app.id] = Job(step: .waiting)
        queue.append(app.id)
        startNext()
    }

    func updateAll() { outdated.forEach(install) }

    func cancel(_ app: CatalogApp) {
        guard let job = jobs[app.id], job.canCancel else { return }
        if let task = job.task {
            task.cancel()
        } else {
            queue.removeAll { $0 == app.id }
            jobs[app.id] = nil
        }
    }

    func cancelAll() async {
        let tasks = jobs.values.compactMap(\.task)
        queue.removeAll()
        jobs = jobs.filter { $0.value.task != nil }
        for job in jobs.values where job.canCancel { job.task?.cancel() }
        for task in tasks { await task.value }
    }

    private func startNext() {
        while !queue.isEmpty, jobs.values.count(where: { $0.task != nil }) < Self.atOnce {
            let id = queue.removeFirst()
            guard let app = catalog?.apps.first(where: { $0.id == id }), case .app(let bundleID, _, _) = app.kind else {
                jobs[id] = nil
                continue
            }
            switch status(of: app) {
            case .available(let download):
                run(app, .init(bundleID: bundleID, name: app.name, download: download, installed: nil))
            case .outdated(let copy, let download):
                run(app, .init(bundleID: bundleID, name: app.name, download: download, installed: copy))
            default:
                jobs[id] = nil
            }
        }
    }

    private func run(_ app: CatalogApp, _ target: Installer.Target) {
        jobs[app.id]?.step = .working(.downloading(received: 0, total: target.download.size))
        jobs[app.id]?.task = Task { [installer] in
            // Only the newest step matters, so a fast download can't flood the window with updates.
            let (steps, feed) = AsyncStream.makeStream(of: Installer.Step.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task { for await step in steps { jobs[app.id]?.step = .working(step) } }
            do {
                installed[target.bundleID] = try await installer.install(target) { feed.yield($0) }
            } catch is CancellationError {
            } catch {
                failures[app.id] = .from(error)
            }
            feed.finish()
            await watcher.value
            jobs[app.id] = nil
            startNext()
        }
    }

    // MARK: Everything else

    func open(_ app: CatalogApp) {
        guard case .app(let bundleID, _, _) = app.kind, let copy = installed[bundleID] else { return }
        failures[app.id] = nil
        Task {
            do { try await RunningApps.open(copy.url, inFront: true) } catch { failures[app.id] = .from(error) }
        }
    }

    func reveal(_ app: CatalogApp) {
        guard case .app(let bundleID, _, _) = app.kind, let copy = installed[bundleID] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([copy.url])
    }

    func isFromHomebrew(_ app: CatalogApp) -> Bool {
        guard case .app(_, let cask, _) = app.kind else { return false }
        return uninstaller.isFromHomebrew(cask: cask)
    }

    func uninstall(_ app: CatalogApp) {
        guard jobs[app.id] == nil, case .app(let bundleID, let cask, _) = app.kind, let copy = installed[bundleID] else { return }
        failures[app.id] = nil
        jobs[app.id] = Job(step: .removing)
        jobs[app.id]?.task = Task { [uninstaller] in
            do {
                try await uninstaller.uninstall(copy, name: app.name, cask: cask)
            } catch {
                failures[app.id] = .from(error)
            }
            rescan()
            jobs[app.id] = nil
            startNext()
        }
    }

    /// The command for a tool: install it, or update it when Homebrew has an older one.
    static func command(formula: String, installed: Version?) -> String {
        "brew \(installed == nil ? "install" : "upgrade") \(Homebrew.tap)/\(formula)"
    }

    #if DEBUG
    /// For screenshots of moments that pass too quickly.
    func pose(_ id: CatalogApp.ID, _ step: Job.Step?, failure: Problem? = nil) {
        jobs[id] = step.map { Job(step: $0) }
        failures[id] = failure
    }
    #endif
}
