import AppKit
import GearsKit
import Observation

/// App icons from the store page, kept on disk so the list is complete without a network.
@MainActor
@Observable
final class Icons {
    private var images: [CatalogApp.ID: NSImage] = [:]
    private let folder: URL
    @ObservationIgnored private var asked: Set<CatalogApp.ID> = []

    init(folder: URL) { self.folder = folder }

    subscript(app: CatalogApp) -> NSImage? { images[app.id] }

    func load(_ apps: [CatalogApp]) async {
        await withTaskGroup(of: (CatalogApp.ID, Data?).self) { group in
            for app in apps where !asked.contains(app.id) {
                asked.insert(app.id)
                let file = folder.appendingPathComponent("\(app.id).webp")
                if let image = NSImage(contentsOf: file) { images[app.id] = image }
                let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSinceNow
                if images[app.id] != nil, let age, age > -7 * 24 * 3600 { continue }
                let url = app.icon
                group.addTask {
                    guard let (data, response) = try? await URLSession.shared.data(from: url),
                          (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? url.isFileURL
                    else { return (app.id, nil) }
                    return (app.id, data)
                }
            }
            for await (id, data) in group {
                guard let data, let image = NSImage(data: data) else {
                    // Not now; the next refresh asks again.
                    asked.remove(id)
                    continue
                }
                images[id] = image
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: folder.appendingPathComponent("\(id).webp"), options: .atomic)
            }
        }
    }
}
