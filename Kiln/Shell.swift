import Foundation

struct ShellError: LocalizedError {
    let command: String
    let status: Int32

    var errorDescription: String? {
        "\(command) stopped with code \(status). Open the log for details."
    }
}

enum Shell {
    /// Runs a program to completion. Output is appended to `log` when given.
    @discardableResult
    static func run(
        _ executable: URL,
        _ arguments: [String] = [],
        environment: [String: String] = [:],
        log: URL? = nil,
        allowFailure: Bool = false
    ) async throws -> Int32 {
        let process = try makeProcess(executable, arguments, environment: environment, log: log)
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
        if status != 0 && !allowFailure {
            throw ShellError(command: executable.lastPathComponent, status: status)
        }
        return status
    }

    /// Starts a program and returns straight away; used for Steam and games,
    /// which keep running long after Kiln stops caring about them.
    @discardableResult
    static func launch(
        _ executable: URL,
        _ arguments: [String] = [],
        environment: [String: String] = [:],
        log: URL? = nil,
        onExit: (@Sendable (Int32) -> Void)? = nil
    ) throws -> Process {
        let process = try makeProcess(executable, arguments, environment: environment, log: log)
        if let onExit {
            process.terminationHandler = { onExit($0.terminationStatus) }
        }
        try process.run()
        return process
    }

    static func output(_ executable: URL, _ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func makeProcess(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String],
        log: URL?
    ) throws -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }

        if let log {
            if !FileManager.default.fileExists(atPath: log.path) {
                try Paths.ensure(log.deletingLastPathComponent())
                FileManager.default.createFile(atPath: log.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: log)
            handle.seekToEndOfFile()
            let stamp = "\n--- \(Date().formatted(date: .abbreviated, time: .standard)) \(executable.lastPathComponent) \(arguments.joined(separator: " "))\n"
            handle.write(Data(stamp.utf8))
            process.standardOutput = handle
            process.standardError = handle
        } else {
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
        }
        return process
    }
}
