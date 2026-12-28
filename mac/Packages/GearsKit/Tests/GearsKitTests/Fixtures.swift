import CryptoKit
import Foundation
@testable import GearsKit

/// A folder that goes away with the test.
final class Scratch: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("gearskit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func folder(_ name: String) throws -> URL {
        let folder = url.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// An app with just enough in it to be recognised.
    @discardableResult
    func app(_ name: String, id: String, version: String, minimum: String = "11.0", in folder: URL) throws -> URL {
        let app = folder.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": name,
                    "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": minimum]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appendingPathComponent("MacOS/\(name)").path)
        try Data(version.utf8).write(to: contents.appendingPathComponent("marker"))
        return app
    }

    func marker(_ app: URL) -> String? {
        try? String(contentsOf: app.appendingPathComponent("Contents/marker"), encoding: .utf8)
    }

    /// Whether any disk image downloaded or made in this folder is still open. Other tests' images don't count.
    func hasOpenImages() async throws -> Bool {
        let info = try await Shell.run("/usr/bin/hdiutil", ["info"])
        return String(decoding: info.output, as: UTF8.self).contains(url.lastPathComponent)
    }

    /// A disk image like the released ones: the app next to a link to /Applications.
    /// `makehybrid` writes it without mounting anything; `create` mounts, and under load leaves disks behind.
    func image(_ name: String, id: String, version: String, minimum: String = "11.0") async throws -> Download {
        let source = try folder("image-\(UUID().uuidString)")
        try app(name, id: id, version: version, minimum: minimum, in: source)
        try FileManager.default.createSymbolicLink(atPath: source.appendingPathComponent("Applications").path, withDestinationPath: "/Applications")
        let file = url.appendingPathComponent("\(UUID().uuidString).dmg")
        let made = try await Shell.run("/usr/bin/hdiutil", ["makehybrid", "-quiet", "-hfs", "-hfs-volume-name", name, "-o", file.path, source.path])
        guard made.status == 0 else { throw Problem.diskImage(made.errors) }
        let data = try Data(contentsOf: file)
        return Download(version: Version(version)!, architecture: .universal, url: file, size: Int64(data.count),
                        sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }
}
