import CryptoKit
import Foundation

/// Downloads files with progress, and picks up where it stopped after a dropped connection.
public final class Downloader: NSObject, Sendable {
    public typealias Progress = @Sendable (_ received: Int64) -> Void

    private struct Transfer {
        var source: URL
        var destination: URL
        var limit: Int64
        var progress: Progress
        var continuation: CheckedContinuation<Void, any Error>
        var failure: Problem?
    }

    private struct State {
        var transfers: [String: Transfer] = [:]
        /// What URLSession needs to continue a download that stopped halfway.
        var halves: [URL: Data] = [:]
    }

    private let state = Locked(State())
    private let folder: URL
    private let configuration: URLSessionConfiguration

    public init(folder: URL) {
        self.folder = folder
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 2 * 3600
        configuration.httpAdditionalHeaders = ["User-Agent": "Gears"]
        self.configuration = configuration
    }

    /// The file `download` describes, checked against its size and checksum. A good copy that is
    /// already here is used again, so trying again after a failed install doesn't download twice.
    public func fetch(_ download: Download, progress: @escaping Progress) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(download.sha256.prefix(16)).dmg")
        if fm.fileExists(atPath: file.path) {
            if Self.sha256(of: file) == download.sha256 { return file }
            try fm.removeItem(at: file)
        }
        if let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free > 0, free < download.size * 4 {
            throw Problem.noSpace
        }

        try await transfer(download.url, to: file, limit: download.size, progress: progress)
        do {
            let size = try fm.attributesOfItem(atPath: file.path)[.size] as? Int64
            guard size == download.size else { throw Problem.wrongSize }
            guard Self.sha256(of: file) == download.sha256 else { throw Problem.checksum }
        } catch {
            try? fm.removeItem(at: file)
            throw error
        }
        return file
    }

    public func discard(_ download: Download) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(download.sha256.prefix(16)).dmg"))
    }

    private func transfer(_ url: URL, to file: URL, limit: Int64, progress: @escaping Progress) async throws {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let half = state.withLock { $0.halves.removeValue(forKey: url) }
            do {
                try await once(url, half: half, to: file, limit: limit, progress: progress)
                return
            } catch let problem as Problem {
                // GitHub's download addresses expire; a half with an old one has to start over.
                if case .server = problem, half != nil { continue }
                throw problem
            } catch let error as URLError where Self.isWorthRetrying(error) && attempt < 3 {
                attempt += 1
                try await Task.sleep(for: .seconds(attempt * 2))
            }
        }
    }

    private static func isWorthRetrying(_ error: URLError) -> Bool {
        [.networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed]
            .contains(error.code)
    }

    private func once(_ url: URL, half: Data?, to file: URL, limit: Int64, progress: @escaping Progress) async throws {
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = half.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: url)
        // Task numbers start over in every session, so each transfer gets a name of its own.
        let key = UUID().uuidString
        task.taskDescription = key
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock {
                    $0.transfers[key] = Transfer(source: url, destination: file, limit: limit, progress: progress, continuation: continuation)
                }
                task.resume()
            }
        } onCancel: {
            task.cancel { [state] half in
                if let half { state.withLock { $0.halves[url] = half } }
            }
        }
    }

    static func sha256(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Downloader: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData written: Int64,
                           totalBytesWritten total: Int64, totalBytesExpectedToWrite expected: Int64) {
        guard let key = downloadTask.taskDescription, let transfer = state.withLock({ $0.transfers[key] }) else { return }
        guard total <= transfer.limit else {
            state.withLock { $0.transfers[key]?.failure = .wrongSize }
            downloadTask.cancel()
            return
        }
        transfer.progress(total)
    }

    /// The file is gone when this returns, so it is moved here and now.
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = downloadTask.taskDescription, let transfer = state.withLock({ $0.transfers[key] }) else { return }
        var failure: Problem?
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = .server(http.statusCode)
        } else {
            do {
                try? FileManager.default.removeItem(at: transfer.destination)
                try FileManager.default.moveItem(at: location, to: transfer.destination)
            } catch {
                failure = .from(error)
            }
        }
        if let failure { state.withLock { $0.transfers[key]?.failure = failure } }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let key = task.taskDescription, let transfer = state.withLock({ $0.transfers.removeValue(forKey: key) }) else { return }
        if let failure = transfer.failure {
            transfer.continuation.resume(throwing: failure)
        } else if let error {
            if let half = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                state.withLock { $0.halves[transfer.source] = half }
            }
            transfer.continuation.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : error)
        } else {
            transfer.continuation.resume()
        }
    }
}

/// A value behind a lock. (`Mutex` needs macOS 15.)
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func withLock<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}
