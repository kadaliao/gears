import Foundation

struct Shell {
    var status: Int32
    var output: Data
    var errors: String

    /// Runs a program with nothing on its standard input. It is stopped after `timeout` seconds.
    static func run(_ program: String, _ arguments: [String], environment: [String: String]? = nil,
                    timeout: TimeInterval = 120) async throws -> Shell {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        return try await withCheckedThrowingContinuation { continuation in
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning { process.terminate() }
            }
            // Both pipes at once: a program blocks when either one is full.
            let queue = DispatchQueue(label: "gears.shell", attributes: .concurrent)
            let box = Box()
            queue.async { box.output = out.fileHandleForReading.readDataToEndOfFile() }
            queue.async { box.errors = err.fileHandleForReading.readDataToEndOfFile() }
            queue.async(flags: .barrier) {
                process.waitUntilExit()
                continuation.resume(returning: Shell(
                    status: process.terminationStatus, output: box.output,
                    errors: String(decoding: box.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
    }

    /// Two fields, each written by one block, read after a barrier.
    private final class Box: @unchecked Sendable {
        var output = Data()
        var errors = Data()
    }

    var lastErrorLine: String {
        errors.split(whereSeparator: \.isNewline).last.map(String.init) ?? "exit \(status)"
    }
}
