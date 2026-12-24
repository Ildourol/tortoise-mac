import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Result of running a subprocess to completion without invoking a shell.
public struct ToolResult: Sendable, Equatable {
    public let status: Int32
    public let output: String
    public let timedOut: Bool

    public var succeeded: Bool { status == 0 && !timedOut }

    public init(status: Int32, output: String, timedOut: Bool) {
        self.status = status
        self.output = output
        self.timedOut = timedOut
    }
}

/// Hardened subprocess runner (derived from `upstream/octomac/Sources/OctoCore/Tools.swift`).
/// Uses argument arrays only and kills the direct process (and group when possible) on timeout (`SEC-13`).
public enum ToolRunner {
    public static func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]? = nil,
        currentDirectory: URL? = nil,
        timeout: Duration? = nil
    ) async throws -> ToolResult {
        let outputURL = FileManager.default.temporaryDirectory
            .appending(path: "tortoise-\(UUID().uuidString).log", directoryHint: .notDirectory)
        FileManager.default.createFile(atPath: outputURL.path(percentEncoded: false), contents: nil)
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let output = try FileHandle(forWritingTo: outputURL)
        defer { try? output.close() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice

        let (exited, signal) = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in signal.finish() }
        try process.run()
        let pid = process.processIdentifier

        let watchdog: Task<Bool, Never>? = timeout.map { limit in
            Task {
                do { try await Task.sleep(for: limit) } catch { return false }
                // Kill process group if this process leads one; fall back to direct PID.
                if pid > 0 {
                    let pgid = getpgid(pid)
                    if pgid == pid {
                        _ = kill(-pid, SIGKILL)
                    } else {
                        _ = kill(pid, SIGKILL)
                    }
                }
                return true
            }
        }
        for await _ in exited {}
        watchdog?.cancel()
        let timedOut = await watchdog?.value ?? false
        let text = (try? String(contentsOf: outputURL, encoding: .utf8)) ?? ""
        return ToolResult(status: process.terminationStatus, output: text, timedOut: timedOut)
    }
}

public extension URL {
    /// Human-friendly path with `~` abbreviation.
    var displayPath: String {
        var path = (path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
        if path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
