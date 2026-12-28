import Foundation
import GearsKit

/// Where things are. A debug build can be pointed elsewhere, to try installs without touching /Applications:
///
///     Gears --catalog <url> --applications <folder> --support <folder> --script "<commands>"
struct Options {
    var catalog = CatalogSource.live
    var applications = ApplicationFolders.standard
    var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Gears", isDirectory: true)
    var caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(bundleID, isDirectory: true)
    var homebrew = Homebrew.find()
    var script: String?
    /// How a downloaded app is checked. A debug build can skip it for test apps, which aren't notarized;
    /// a release build has no way around it.
    var check: Installer.Check = { try Signature.verify($0, bundleID: $1) }
    /// Only a released copy replaces itself, never one that was just built.
    var canUpdateItself: Bool { skipsChecks || Signature.isReleaseBuild(bundleID: Self.bundleID) }
    private var skipsChecks = false

    static let bundleID = Bundle.main.bundleIdentifier ?? "com.kadaliao.gears"
    static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(Version.init)

    static let current: Options = {
        var options = Options()
        #if DEBUG
        if ProcessInfo.processInfo.environment["GEARS_SKIP_SIGNATURE"] == "1" {
            options.skipsChecks = true
            options.check = { _, _ in }
        }
        var words = CommandLine.arguments.dropFirst().makeIterator()
        while let word = words.next() {
            switch word {
            case "--catalog": options.catalog = words.next().flatMap(URL.init(string:)) ?? options.catalog
            case "--applications":
                guard let path = words.next() else { break }
                options.applications = ApplicationFolders([URL(fileURLWithPath: path, isDirectory: true)])
            case "--support":
                guard let path = words.next() else { break }
                options.support = URL(fileURLWithPath: path, isDirectory: true)
                options.caches = options.support.appendingPathComponent("Caches", isDirectory: true)
            case "--homebrew": options.homebrew = words.next().map { Homebrew(prefix: URL(fileURLWithPath: $0, isDirectory: true)) }
            case "--script": options.script = words.next()
            default: break
            }
        }
        #endif
        return options
    }()
}
