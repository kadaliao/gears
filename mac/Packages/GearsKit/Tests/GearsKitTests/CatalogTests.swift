import Foundation
import Testing
@testable import GearsKit

@Suite struct VersionTests {
    @Test func order() throws {
        #expect(Version("0.9.0")! < Version("0.10.0")!)
        #expect(Version("0.5")! == Version("0.5.0")!)
        #expect(Version("0.5")!.hashValue == Version("0.5.0")!.hashValue)
        #expect(Version("v1.2")! > Version("1.1.9")!)
        #expect(Version("0.5")! < Version("0.5.1")!)
        #expect(Version("0")! == Version("0.0.0")!)
        for bad in ["", "v", "1.", "1.2-beta.1", "1..2", "一.2", "-1"] { #expect(Version(bad) == nil) }
    }
}

@Suite struct CatalogTests {
    static let sha = String(repeating: "ab", count: 32)

    static func download(_ change: [String: Any] = [:]) -> [String: Any] {
        ["platform": "mac", "arch": "universal", "version": "1.2.0", "size": 1000, "sha256": sha,
         "url": "https://github.com/kadaliao/thing/releases/download/v1.2.0/Thing-1.2.0.dmg"].merging(change) { $1 }
    }

    static func entry(_ id: String, _ change: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "name": ["en": "Thing", "zh": "东西"], "tagline": ["en": "Does", "zh": "做"], "group": "daily", "version": "1.2.0",
         "bundle_id": "com.kadaliao.thing", "cask": "thing", "page": "https://kadaliao.github.io/gears/thing/",
         "source": "https://github.com/kadaliao/thing", "icon": "https://kadaliao.github.io/gears/assets/thing/icon.webp",
         "downloads": [download()]].merging(change) { $1 }
    }

    static func data(_ apps: [Any], _ more: [String: Any] = [:]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schema": 1, "team_id": "SOMEONEELSE", "apps": apps].merging(more) { $1 })
    }

    @Test func readsAnApp() throws {
        let catalog = try Catalog.decode(Self.data([Self.entry("thing", ["min_macos": "15"])]))
        let app = try #require(catalog.apps.first)
        #expect(app.minimumSystem == Version("15"))
        #expect(catalog.groups.map(\.id) == ["daily"])
        let tahoe = Machine(system: Version("26.1")!, isAppleSilicon: true)
        #expect(try app.download(for: tahoe)?.get().version == Version("1.2"))
        #expect(app.download(for: Machine(system: Version("14.6")!, isAppleSilicon: true)) == .failure(.needsSystem(Version("15")!)))
    }

    /// An entry this version can't read, or won't trust, is left out; the others still show.
    @Test(arguments: [
        ["url": "http://github.com/kadaliao/thing/releases/download/v1/T.dmg"],
        ["url": "https://example.com/kadaliao/thing/T.dmg"],
        ["url": "https://github.com/someone/thing/releases/download/v1/T.dmg"],
        ["url": "https://github.com/kadaliao/../someone/T.dmg"],
        ["url": "https://github.com/kadaliao/thing/releases/download/v1/T.zip"],
        ["sha256": "abc"], ["sha256": String(repeating: "z", count: 64)],
        ["size": 0], ["version": "latest"], ["platform": "windows"], ["arch": "sparc"],
    ] as [[String: any Sendable]])
    func leavesOutBadDownloads(_ change: [String: any Sendable]) throws {
        let bad = Self.entry("bad", ["downloads": [Self.download(change)]])
        let catalog = try Catalog.decode(Self.data([bad, Self.entry("thing")]))
        #expect(catalog.apps.map(\.id) == ["thing"])
    }

    @Test func leavesOutBadEntries() throws {
        let catalog = try Catalog.decode(Self.data([
            Self.entry("a", ["bundle_id": "x\" or anchor apple"]), Self.entry("../b"), ["id": "c"], 7, Self.entry("d", ["page": "file:///etc/passwd"]),
            Self.entry("thing", ["cask": "--zap"]),
        ]))
        #expect(catalog.apps.map(\.id) == ["thing"])
        guard case .app(_, let cask, _) = catalog.apps[0].kind else { Issue.record("not an app"); return }
        #expect(cask == nil)
        #expect(throws: Problem.catalogUnreadable) { try Catalog.decode(Data("<html>".utf8)) }
        #expect(throws: Problem.catalogUnreadable) { try Catalog.decode(Self.data([])) }
    }

    /// A later format can't be read, but it can still say which Gears can read it.
    @Test func newerFormatStillNamesTheClient() throws {
        let data = try JSONSerialization.data(withJSONObject: ["schema": 2, "client": Self.download(), "apps": "moved"])
        #expect(throws: Problem.clientTooOld) { try Catalog.decode(data) }
        #expect(Catalog.client(in: data)?.version == Version("1.2.0"))
    }

    @Test func picksTheRightChip() throws {
        let both = Self.entry("both", ["downloads": [Self.download(["arch": "x64"]), Self.download(["arch": "arm64"])]])
        let armOnly = Self.entry("arm", ["downloads": [Self.download(["arch": "arm64"])]])
        let catalog = try Catalog.decode(Self.data([both, armOnly]))
        let intel = Machine(system: Version("26")!, isAppleSilicon: false), arm = Machine(system: Version("26")!, isAppleSilicon: true)
        #expect(try catalog.apps[0].download(for: intel)?.get().architecture == .x64)
        #expect(try catalog.apps[0].download(for: arm)?.get().architecture == .arm64)
        #expect(catalog.apps[1].download(for: intel) == .failure(.needsAppleSilicon))
    }

    @Test func commandLineTool() throws {
        let tool = Self.entry("tool", ["bundle_id": NSNull(), "cask": NSNull(), "formula": "tool",
                                       "downloads": [Self.download(["url": "https://github.com/kadaliao/tool/t.tar.gz"])]])
        let catalog = try Catalog.decode(Self.data([tool]))
        #expect(catalog.apps[0].kind == .commandLine(formula: "tool", version: Version("1.2.0")!))
    }

    /// The catalog this repository builds, when it has been built.
    static let built = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../../dist/catalog.json").standardizedFileURL
    @Test(.enabled(if: FileManager.default.fileExists(atPath: built.path)))
    func readsTheRealCatalogWhole() throws {
        let data = try Data(contentsOf: Self.built)
        let listed = try #require((JSONSerialization.jsonObject(with: data) as? [String: Any])?["apps"] as? [[String: Any]])
        let catalog = try Catalog.decode(data)
        #expect(catalog.apps.map(\.id) == listed.map { $0["id"] as? String })
        for app in catalog.apps { if case .app(_, let cask, _) = app.kind { #expect(cask != nil) } }
    }
}
