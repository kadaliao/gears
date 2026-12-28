import Foundation

enum DiskImage {
    /// Opens a disk image out of sight, hands its folder to `body`, and closes it again whatever happens.
    static func withContents<T: Sendable>(of image: URL, _ body: (URL) async throws -> T) async throws -> T {
        let fm = FileManager.default
        let mount = fm.temporaryDirectory.appendingPathComponent("gears-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { rmdir(mount.path) }

        // The checksum was compared already, so hdiutil needn't verify the image a second time.
        let attach = try await Shell.run("/usr/bin/hdiutil", [
            "attach", image.path, "-mountpoint", mount.path, "-nobrowse", "-readonly", "-noverify", "-noautoopen", "-plist",
        ])
        guard attach.status == 0, let device = device(in: attach.output) else { throw Problem.diskImage(attach.lastErrorLine) }

        let result: Result<T, any Error>
        do { result = .success(try await body(mount)) } catch { result = .failure(error) }
        await detach(device)
        return try result.get()
    }

    /// The whole disk, such as /dev/disk5, rather than the folder: it still names the image when a first try
    /// got no further than unmounting the volume.
    private static func device(in plist: Data) -> String? {
        let info = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
        let entities = info?["system-entities"] as? [[String: Any]] ?? []
        return entities.compactMap { $0["dev-entry"] as? String }.min { $0.count < $1.count }
    }

    /// Spotlight or a virus scanner may still be looking at it, so it can take a few tries.
    /// Detached from the task: a cancelled install closes its disk image too.
    private static func detach(_ device: String) async {
        await Task.detached {
            for attempt in 0..<8 {
                let force = attempt >= 4 ? ["-force"] : []
                if let result = try? await Shell.run("/usr/bin/hdiutil", ["detach", device] + force),
                   result.status == 0 || !FileManager.default.fileExists(atPath: device) { return }
                try? await Task.sleep(for: .milliseconds(250 * (attempt + 1)))
            }
        }.value
    }
}
