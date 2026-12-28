import Foundation

/// The store's list of apps, from `catalog.json` on the website.
///
/// The catalog decides what is offered, but it isn't trusted with what may be installed: the team
/// that must have signed an app is `Signature.team`, built into this client, whatever the file says.
public struct Catalog: Sendable, Equatable {
    public struct Group: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
    }

    /// The newest Gears itself, once there is a release of it.
    public var client: Download?
    public var groups: [Group]
    public var apps: [CatalogApp]
}

public struct Download: Hashable, Sendable {
    public enum Architecture: String, Sendable, Decodable {
        case universal, arm64, x64
    }

    public var version: Version
    public var architecture: Architecture
    public var url: URL
    public var size: Int64
    public var sha256: String
}

public struct CatalogApp: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// A Mac app in a disk image. `cask` is its name in the Homebrew tap.
        case app(bundleID: String, cask: String?, downloads: [Download])
        /// Only a command-line tool, which Homebrew installs.
        case commandLine(formula: String, version: Version)
    }

    public var id: String
    public var name: String
    public var tagline: String
    public var group: String
    public var kind: Kind
    public var minimumSystem: Version?
    public var page: URL
    public var source: URL
    public var icon: URL

    /// The download for this Mac, or why there is none.
    public func download(for machine: Machine) -> Result<Download, Problem>? {
        guard case .app(_, _, let downloads) = kind else { return nil }
        if let minimumSystem, machine.system < minimumSystem { return .failure(.needsSystem(minimumSystem)) }
        let wanted: Download.Architecture = machine.isAppleSilicon ? .arm64 : .x64
        if let match = downloads.first(where: { $0.architecture == wanted }) ?? downloads.first(where: { $0.architecture == .universal }) {
            return .success(match)
        }
        return .failure(.needsAppleSilicon)
    }
}

// MARK: - Reading

extension Catalog {
    static let schema = 1

    public static func decode(_ data: Data) throws -> Catalog {
        let decoder = JSONDecoder()
        guard let head = try? decoder.decode(Head.self, from: data) else { throw Problem.catalogUnreadable }
        guard head.schema == schema else { throw Problem.clientTooOld }
        guard let body = try? decoder.decode(Body.self, from: data) else { throw Problem.catalogUnreadable }
        let apps = body.apps.compactMap { $0.value?.checked() }
        guard !apps.isEmpty else { throw Problem.catalogUnreadable }

        // Groups in the order the catalog lists them; an app whose group has no title still shows up.
        var groups = (body.groups ?? []).map { Group(id: $0.id, title: $0.title.text) }
        for app in apps where !groups.contains(where: { $0.id == app.group }) {
            groups.append(Group(id: app.group, title: fallbackTitles[app.group]?.text ?? app.group))
        }
        groups.removeAll { group in !apps.contains { $0.group == group.id } }
        return Catalog(client: head.client?.checked(), groups: groups, apps: apps)
    }

    /// The newest Gears named in a catalog this version can't otherwise read.
    public static func client(in data: Data) -> Download? {
        (try? JSONDecoder().decode(Head.self, from: data))?.client?.checked()
    }

    private static let fallbackTitles: [String: Bilingual] = [
        "daily": Bilingual(en: "Every day", zh: "每天用"),
        "desktop": Bilingual(en: "Fun for the desktop", zh: "桌面上的乐子"),
        "agents": Bilingual(en: "For people who build with AI", zh: "和 AI 一起写代码"),
        "selfhost": Bilingual(en: "Run it yourself", zh: "自己部署"),
    ]

    private struct Head: Decodable {
        var schema: Int
        var client: RawDownload?
    }

    private struct Body: Decodable {
        struct Group: Decodable {
            var id: String
            var title: Bilingual
        }
        var groups: [Group]?
        var apps: [Lossy<RawApp>]
    }

    /// One entry this version can't read must not hide all the others.
    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct RawDownload: Decodable {
        var platform: String
        var arch: String
        var version: String
        var url: String
        var size: Int64
        var sha256: String

        /// Only files from the author's own GitHub releases, with a usable checksum.
        func checked() -> Download? {
            guard platform == "mac",
                  let architecture = Download.Architecture(rawValue: arch),
                  let version = Version(version),
                  let url = URL(string: url), Self.isTrusted(url), url.pathExtension == "dmg",
                  size > 0, size < 4 << 30,
                  sha256.count == 64, sha256.allSatisfy(\.isHexDigit)
            else { return nil }
            return Download(version: version, architecture: architecture, url: url, size: size, sha256: sha256.lowercased())
        }

        private static func isTrusted(_ url: URL) -> Bool {
            #if DEBUG
            if url.isFileURL { return true } // test apps on this disk
            #endif
            return url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/kadaliao/") && !url.path.contains("..")
        }
    }

    private struct RawApp: Decodable {
        var id: String
        var name: Bilingual
        var tagline: Bilingual
        var group: String
        var version: String
        var bundle_id: String?
        var cask: String?
        var formula: String?
        var min_macos: String?
        var page: String
        var source: String
        var icon: String
        var downloads: [Lossy<RawDownload>]

        func checked() -> CatalogApp? {
            guard isPlain(id), let page = web(page), let source = web(source), let icon = web(icon) else { return nil }
            let images = downloads.compactMap { $0.value?.checked() }
            let kind: CatalogApp.Kind
            if let bundle_id, isPlain(bundle_id), !images.isEmpty {
                kind = .app(bundleID: bundle_id, cask: cask.flatMap { isPlain($0) ? $0 : nil }, downloads: images)
            } else if let formula, isPlain(formula), let version = Version(version) {
                kind = .commandLine(formula: formula, version: version)
            } else {
                return nil
            }
            return CatalogApp(id: id, name: name.text, tagline: tagline.text, group: group, kind: kind,
                              minimumSystem: min_macos.flatMap(Version.init), page: page, source: source, icon: icon)
        }

        private func web(_ text: String) -> URL? {
            guard let url = URL(string: text), url.scheme == "https", url.host != nil else { return nil }
            return url
        }
    }
}

/// Identifiers end up in file paths, signature requirements and commands: letters, digits, dots, dashes.
func isPlain(_ text: String) -> Bool {
    !text.isEmpty && !text.hasPrefix("-") && !text.hasPrefix(".")
        && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
}
