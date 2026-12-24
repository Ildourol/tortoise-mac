import Foundation

/// Parses macOS `.ips` crash reports (`bug_type == 309`) for Wine/WoW native crashes.
/// Derived from `upstream/octomac/Sources/OctoCore/MacCrashReport.swift`.
public struct MacCrashReport: Sendable, Equatable {
    public let file: String
    public let process: String
    public let exception: String
    public let image: String?
    public let thread: String?

    public var summary: String {
        var text = "\(process) stopped on \(exception)"
        if let image { text += " in \(image)" }
        if let thread { text += " (thread \(thread))" }
        return text + ". macOS crash report: \(file) in ~/Library/Logs/DiagnosticReports."
    }

    public static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Logs/DiagnosticReports", directoryHint: .isDirectory)
    }

    public static func newest(in folder: URL = folder, since start: Date, runtime: URL) -> MacCrashReport? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let recent = files.compactMap { file -> (URL, Date)? in
            guard file.pathExtension == "ips",
                  let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true,
                  Int64(values.fileSize ?? Int.max) < LogRedactor.maxCrashReportBytes,
                  let date = values.contentModificationDate, date >= start
            else { return nil }
            return (file, date)
        }
        for (file, _) in recent.sorted(by: { $0.1 > $1.1 }) where !file.lastPathComponent.hasPrefix("ExcUserFault_") {
            if let data = try? Data(contentsOf: file),
               let report = parse(data, file: file.lastPathComponent, runtime: runtime) {
                return report
            }
        }
        return nil
    }

    public static func parse(_ data: Data, file: String, runtime: URL) -> MacCrashReport? {
        guard let (header, body) = split(data),
              "\(header["bug_type"] ?? "")" == "309",
              !flag(header["is_simulated"]),
              !flag(body["isSimulated"])
        else { return nil }
        let path = body["procPath"] as? String ?? ""
        let name = body["procName"] as? String ?? header["app_name"] as? String ?? (path as NSString).lastPathComponent
        guard isOurs(path: path, name: name, runtime: runtime) else { return nil }

        let exception = body["exception"] as? [String: Any]
        var what = exception?["type"] as? String ?? "a crash"
        if let signal = exception?["signal"] as? String { what += " (\(signal))" }
        var image: String?
        var thread: String?
        if let index = body["faultingThread"] as? Int,
           let threads = body["threads"] as? [[String: Any]],
           threads.indices.contains(index) {
            let crashed = threads[index]
            thread = crashed["name"] as? String ?? crashed["queue"] as? String
            if let frame = (crashed["frames"] as? [[String: Any]])?.first,
               let imageIndex = frame["imageIndex"] as? Int,
               let images = body["usedImages"] as? [[String: Any]],
               images.indices.contains(imageIndex) {
                image = images[imageIndex]["name"] as? String
            }
        }
        return MacCrashReport(file: file, process: name, exception: what, image: image, thread: thread)
    }

    private static func split(_ data: Data) -> (header: [String: Any], body: [String: Any])? {
        guard let newline = data.firstIndex(of: UInt8(ascii: "\n")),
              let header = try? JSONSerialization.jsonObject(with: data[..<newline]) as? [String: Any],
              let body = try? JSONSerialization.jsonObject(with: data[data.index(after: newline)...]) as? [String: Any]
        else { return nil }
        return (header, body)
    }

    private static func flag(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? false
    }

    private static func isOurs(path: String, name: String, runtime: URL) -> Bool {
        let lower = name.lowercased()
        let runtimePath = runtime.path(percentEncoded: false)
        return path.hasPrefix(runtimePath) || lower.hasPrefix("wine") || lower.hasSuffix(".exe")
    }
}
