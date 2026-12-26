import Foundation

/// User observations, stored in launcher preferences. Never authorizes patches or downloads.
public struct ModSession: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        public let path: String
        public let digest: String?
    }
    public let executable: String
    public let files: [File]

    public init(_ report: ClientInspectionReport) {
        executable = report.exeInfo.sha256
        let scan = report.compatibility
        files = ([scan.loader, scan.patcher] + scan.rows.filter(\.listed)).map {
            File(path: $0.path, digest: $0.sha256)
        }
    }

    public func changes(from old: Self) -> [String] {
        var result = executable == old.executable ? [] : ["WoW.exe changed"]
        for file in files {
            if let prior = old.files.first(where: { $0.path == file.path }) {
                if prior.digest != file.digest { result.append(file.path + " changed") }
            } else { result.append(file.path + " added") }
        }
        for file in old.files where !files.contains(where: { $0.path == file.path }) {
            result.append(file.path + " removed")
        }
        if result.isEmpty && files != old.files { result.append("DLL load order changed") }
        return result
    }
}

public struct ModHistory: Codable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        case unconfirmed = "Session ended early · game startup unconfirmed"
        case cancelled = "VanillaFixes cancelled"
        case started = "Started · outcome unknown"
        case exited = "Exited · awaiting your assessment"
        case failed = "Crash or launcher error detected"
        case confirmed = "Marked working by you"
    }
    public private(set) var working: [ModSession] = []
    public private(set) var last: ModSession?
    public private(set) var outcome: Outcome?
    public init() {}

    public mutating func record(_ session: ModSession, outcome: Outcome) {
        last = session
        self.outcome = outcome
        if outcome == .confirmed || outcome == .failed {
            working.removeAll { $0 == session }
            if outcome == .confirmed { working.insert(session, at: 0) }
            working = Array(working.prefix(10))
        }
    }

    public func requiresTrial(_ session: ModSession) -> Bool {
        if last == session && outcome == .failed { return true }
        return !working.isEmpty && !working.contains(session)
    }

    public func summary(for session: ModSession) -> String {
        if last == session, let outcome { return outcome.rawValue }
        if working.contains(session) { return Outcome.confirmed.rawValue }
        guard let previous = working.first ?? last else { return "No previous VanillaFixes session" }
        return "Untested combination · " + session.changes(from: previous).joined(separator: ", ")
    }
}
