import Foundation

/// Gets the catalog, and keeps the last good copy for when there is no network.
public struct CatalogSource: Sendable {
    public static let live = URL(string: "https://kadaliao.github.io/gears/catalog.json")!

    var url: URL
    var cache: URL

    public init(url: URL = CatalogSource.live, folder: URL) {
        self.url = url
        cache = folder.appendingPathComponent("catalog.json")
    }

    /// The copy from last time, and when it was fetched.
    public func saved() -> (catalog: Catalog, date: Date)? {
        guard let data = try? Data(contentsOf: cache), let catalog = try? Catalog.decode(data),
              let date = try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (catalog, date)
    }

    public func fetch() async throws -> Catalog {
        let data = try await load()
        let catalog = try Catalog.decode(data)
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cache, options: .atomic)
        return catalog
    }

    /// The newest Gears, even when the rest of the catalog has moved on to a format this version can't read.
    public func fetchClient() async -> Download? {
        guard let data = try? await load() else { return nil }
        return Catalog.client(in: data)
    }

    private func load() async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20)
        request.setValue("Gears", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Problem.server(http.statusCode) }
            return data
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Problem.from(error)
        }
    }
}
