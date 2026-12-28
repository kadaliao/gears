import Foundation
import Testing
@testable import GearsKit

@Suite struct InstallTests {
    let scratch: Scratch
    let applications: URL
    let id = "com.kadaliao.gears.fixture"

    init() throws {
        scratch = try Scratch()
        applications = try scratch.folder("Applications")
    }

    func installer(check: @escaping Installer.Check = { _, _ in }, system: String = "26.0") throws -> Installer {
        Installer(downloader: Downloader(folder: try scratch.folder("Downloads")), folders: ApplicationFolders([applications]),
                  machine: Machine(system: Version(system)!, isAppleSilicon: true), check: check)
    }

    func target(_ download: Download, over installed: InstalledApp? = nil) -> Installer.Target {
        .init(bundleID: id, name: "Fixture", download: download, installed: installed)
    }

    var installed: InstalledApp? { ApplicationFolders([applications]).scan(for: [id])[id] }
    var downloads: [String] { (try? FileManager.default.contentsOfDirectory(atPath: scratch.url.appendingPathComponent("Downloads").path)) ?? [] }

    @Test func installsAndUpdates() async throws {
        let steps = Locked<[Installer.Step]>([])
        let first = try await installer().install(target(scratch.image("Fixture", id: id, version: "1.0.0"))) { step in steps.withLock { $0.append(step) } }
        #expect(first == installed)
        #expect(scratch.marker(first.url) == "1.0.0")
        #expect(steps.withLock { $0 }.suffix(2) == [.checking, .replacing])
        #expect(downloads.isEmpty)

        // The person renamed it. The update keeps the name.
        let renamed = applications.appendingPathComponent("My Fixture.app", isDirectory: true)
        try FileManager.default.moveItem(at: first.url, to: renamed)
        let second = try await installer().install(target(scratch.image("Fixture", id: id, version: "1.1.0"), over: installed)) { _ in }
        #expect(second.url.lastPathComponent == "My Fixture.app")
        #expect(scratch.marker(renamed) == "1.1.0")
        #expect(try FileManager.default.contentsOfDirectory(atPath: applications.path) == ["My Fixture.app"])
        #expect(try await !scratch.hasOpenImages())
    }

    /// Whatever is wrong with the new version, the old one is still there and nothing is left behind.
    @Test func aBadUpdateChangesNothing() async throws {
        let old = InstalledApp(url: try scratch.app("Fixture", id: id, version: "1.0.0", in: applications), bundleID: id, version: Version("1.0.0")!)
        async let goodImage = scratch.image("Fixture", id: id, version: "1.1.0")
        async let otherImage = scratch.image("Fixture", id: "com.example.other", version: "1.1.0")
        async let pickyImage = scratch.image("Fixture", id: id, version: "1.1.0", minimum: "27.0")
        let (good, other, picky) = try await (goodImage, otherImage, pickyImage)

        var bad = good
        bad.sha256 = String(repeating: "0", count: 64)
        await #expect(throws: Problem.checksum) { try await installer().install(target(bad, over: old)) { _ in } }
        bad = good
        bad.size += 1
        await #expect(throws: Problem.wrongSize) { try await installer().install(target(bad, over: old)) { _ in } }
        bad = good
        bad.version = Version("1.2.0")!
        await #expect(throws: Problem.wrongApp("Fixture 1.1.0")) { try await installer().install(target(bad, over: old)) { _ in } }
        await #expect(throws: Problem.noApp) { try await installer().install(target(other, over: old)) { _ in } }
        await #expect(throws: Problem.signature("no")) {
            try await installer(check: { _, _ in throw Problem.signature("no") }).install(target(good, over: old)) { _ in }
        }
        await #expect(throws: Problem.needsSystem(Version("27.0")!)) { try await installer().install(target(picky, over: old)) { _ in } }

        #expect(scratch.marker(old.url) == "1.0.0")
        #expect(try FileManager.default.contentsOfDirectory(atPath: applications.path) == ["Fixture.app"])
        #expect(downloads.isEmpty || downloads.count == 1) // only a wrong app inside a good download may stay
        #expect(try await !scratch.hasOpenImages())
    }

    /// The real check, on an app nobody signed.
    @Test func refusesUnsignedApps() async throws {
        let image = try await scratch.image("Fixture", id: id, version: "1.0.0")
        let strict = Installer(downloader: Downloader(folder: try scratch.folder("Downloads")), folders: ApplicationFolders([applications]))
        do {
            _ = try await strict.install(target(image)) { _ in }
            Issue.record("installed an unsigned app")
        } catch let problem as Problem {
            guard case .signature = problem else { Issue.record("\(problem)"); return }
        }
        #expect(installed == nil)
    }

    @Test func leavesAnotherAppWithTheSameNameAlone() async throws {
        let stranger = try scratch.app("Fixture", id: "com.example.stranger", version: "9.0", in: applications)
        let image = try await scratch.image("Fixture", id: id, version: "1.0.0")
        await #expect(throws: Problem.inTheWay(stranger.path)) { try await installer().install(target(image)) { _ in } }
        #expect(scratch.marker(stranger) == "9.0")
    }

    @Test func cancelling() async throws {
        let image = try await scratch.image("Fixture", id: id, version: "1.0.0")
        let installer = try installer(check: { _, _ in withUnsafeCurrentTask { $0?.cancel() } })
        let target = target(image)
        let work = Task { try await installer.install(target) { _ in } }
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(installed == nil)
        #expect(try await !scratch.hasOpenImages())
    }

    @Test func scanning() throws {
        let personal = try scratch.folder("Personal")
        try scratch.app("Fixture", id: id, version: "2.0", in: personal)
        try scratch.app("Other", id: "com.example.other", version: "1.0", in: applications)
        let folders = ApplicationFolders([applications, personal])
        #expect(folders.scan(for: [id])[id]?.version == Version("2.0"))
        let sub = try scratch.folder("Applications/Tools")
        try scratch.app("Fixture", id: id, version: "1.0", in: sub)
        #expect(folders.scan(for: [id])[id]?.version == Version("1.0"))
        #expect(folders.scan(for: [id]).count == 1)
    }

    @Test func uninstalling() async throws {
        let app = InstalledApp(url: try scratch.app("Fixture \(UUID().uuidString)", id: id, version: "1.0.0", in: applications), bundleID: id, version: Version("1.0.0")!)
        let trashed = try #require(try await Uninstaller(homebrew: nil).uninstall(app, name: "Fixture", cask: "fixture"))
        #expect(installed == nil)
        #expect(scratch.marker(trashed) == "1.0.0")
        try FileManager.default.removeItem(at: trashed)
        // Someone put a different app there in the meantime.
        try scratch.app("Fixture", id: "com.example.other", version: "1.0", in: applications)
        let gone = InstalledApp(url: applications.appendingPathComponent("Fixture.app"), bundleID: id, version: Version("1.0.0")!)
        await #expect(throws: Problem.noApp) { try await Uninstaller(homebrew: nil).uninstall(gone, name: "Fixture", cask: nil) }
    }

    @Test func homebrewRecords() throws {
        let prefix = try scratch.folder("brew")
        for path in ["Caskroom/thing/1.0", "Caskroom/empty/.metadata", "Cellar/tool/0.9.0", "Cellar/tool/0.10.0_1"] { _ = try scratch.folder("brew/\(path)") }
        let homebrew = Homebrew(prefix: prefix)
        #expect(homebrew.hasCask("thing"))
        #expect(!homebrew.hasCask("empty"))
        #expect(!homebrew.hasCask("../Cellar"))
        #expect(homebrew.version(ofFormula: "tool") == Version("0.10.0"))
        #expect(homebrew.version(ofFormula: "other") == nil)
    }
}

/// Against the author's real, installed apps. Skipped on Macs without them.
@Suite struct SignatureTests {
    static let real = URL(fileURLWithPath: "/Applications/Exit.app")
    static let realID = "io.github.kadaliao.Exit"
    static var here: Bool { AppInfo(of: real)?.bundleID == realID }

    @Test(.enabled(if: here)) func acceptsTheRealThing() throws {
        try Signature.verify(Self.real, bundleID: Self.realID)
    }

    @Test(.enabled(if: here)) func refusesEverythingElse() throws {
        func refuses(_ app: URL, _ id: String) {
            #expect { try Signature.verify(app, bundleID: id) } throws: { if case .signature = $0 as? Problem { true } else { false } }
        }
        refuses(Self.real, "com.kadaliao.islander")
        refuses(URL(fileURLWithPath: "/System/Applications/Calculator.app"), "com.apple.calculator")
        refuses(Self.real, "x\" or anchor apple or identifier \"y")

        let scratch = try Scratch()
        let copy = scratch.url.appendingPathComponent("Exit.app")
        try FileManager.default.copyItem(at: Self.real, to: copy)
        try Signature.verify(copy, bundleID: Self.realID)
        try Data("changed".utf8).write(to: copy.appendingPathComponent("Contents/Resources/extra.txt"))
        refuses(copy, Self.realID)
    }

    @Test func theTestRunnerIsNotARelease() {
        #expect(!Signature.isReleaseBuild(bundleID: "com.kadaliao.gears"))
    }
}
