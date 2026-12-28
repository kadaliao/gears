import Foundation

/// A Homebrew that is already on this Mac. Gears doesn't need one; it only keeps its records straight.
public struct Homebrew: Sendable {
    public static let tap = "kadaliao/tap"
    public var prefix: URL

    public init(prefix: URL) { self.prefix = prefix }

    public static func find() -> Homebrew? {
        for path in ["/opt/homebrew", "/usr/local"] where FileManager.default.isExecutableFile(atPath: path + "/bin/brew") {
            return Homebrew(prefix: URL(fileURLWithPath: path, isDirectory: true))
        }
        return nil
    }

    public func hasCask(_ cask: String) -> Bool {
        guard isPlain(cask) else { return false }
        let versions = try? FileManager.default.contentsOfDirectory(atPath: prefix.appendingPathComponent("Caskroom/\(cask)").path)
        return versions?.contains { !$0.hasPrefix(".") } ?? false
    }

    /// The version of a command-line tool, or nil when Homebrew hasn't installed it.
    public func version(ofFormula formula: String) -> Version? {
        guard isPlain(formula) else { return nil }
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: prefix.appendingPathComponent("Cellar/\(formula)").path)) ?? []
        // A rebuild of the same version is called 0.9.1_1.
        return versions.compactMap { Version(String($0.prefix { $0 != "_" })) }.max()
    }

    static func forgetCommand(_ cask: String) -> String { "brew uninstall --cask --force \(cask)" }

    /// Clears the record of an app that has already gone to the Trash, and the commands linked from it.
    /// Otherwise the next `brew upgrade` would bring the app back.
    func forget(cask: String) async throws {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(prefix.path)/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        environment["HOMEBREW_NO_COLOR"] = "1"
        let result: Shell
        do {
            result = try await Shell.run(prefix.path + "/bin/brew", ["uninstall", "--cask", "--force", cask], environment: environment)
        } catch {
            throw Problem.homebrew(command: Self.forgetCommand(cask), why: error.localizedDescription)
        }
        guard result.status == 0, !hasCask(cask) else {
            throw Problem.homebrew(command: Self.forgetCommand(cask), why: result.lastErrorLine)
        }
    }
}
