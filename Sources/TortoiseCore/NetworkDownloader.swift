#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// Network errors for Tortoise runtime downloads and optional feeds (zero OctoWoW branding).
public enum TortoiseNetworkError: Error, Equatable, LocalizedError {
    case blockedOrInsecureURL(URL)
    case hostNotFound(String)
    case notSecure(host: String, detail: String)
    case unreachable(host: String, detail: String)
    case httpStatus(Int, URL)
    case unexpectedResponse(String)
    case sizeMismatch(URL, expected: Int64, actual: Int64)

    public var errorDescription: String? {
        switch self {
        case .blockedOrInsecureURL(let url):
            "Blocked non-HTTPS or disallowed URL: \(url.absoluteString)"
        case .hostNotFound(let host):
            "Couldn't look up \(Self.serverName(host)): DNS returned no address."
        case .notSecure(let host, let detail):
            "Couldn't establish a secure TLS connection to \(Self.serverName(host)): \(Self.sentence(detail))"
        case .unreachable(let host, let detail):
            "Couldn't reach \(Self.serverName(host)): \(Self.sentence(detail))"
        case .httpStatus(let status, let url):
            "\(url.host() ?? "The server") answered HTTP \(status) for \(url.lastPathComponent)."
        case .unexpectedResponse(let why):
            "Unexpected server response: \(why)."
        case .sizeMismatch(let url, let expected, let actual):
            "\(url.lastPathComponent): received \(actual) bytes, expected \(expected)."
        }
    }

    static func from(_ error: URLError) -> any Error {
        let host = error.failingURL?.host()
        switch error.code {
        case .cancelled:
            return error
        case .cannotFindHost, .dnsLookupFailed:
            return TortoiseNetworkError.hostNotFound(host ?? "the server")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .clientCertificateRequired:
            guard let host else { return error }
            return TortoiseNetworkError.notSecure(host: host, detail: error.localizedDescription)
        default:
            guard let host else { return error }
            return TortoiseNetworkError.unreachable(host: host, detail: error.localizedDescription)
        }
    }

    static func serverName(_ host: String) -> String {
        let lower = host.lowercased()
        if lower == "github.com" || lower.hasSuffix(".github.com") || lower.hasSuffix(".githubusercontent.com") {
            return "GitHub (\(host))"
        }
        return host
    }

    private static func sentence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.hasSuffix(".") || trimmed.hasSuffix("!") || trimmed.hasSuffix("?") ? trimmed : trimmed + "."
    }
}

public extension URLSessionConfiguration {
    /// Ephemeral session with no shared cookies/cache, 60s timeout, and Tortoise User-Agent.
    static var tortoiseDefault: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": LauncherIdentity.userAgent]
        return config
    }
}

/// Resumable HTTPS-only downloader into `<destination>.part`, atomically moved into place on completion.
/// Enforces `OctoIsolation` and `HTTPSRedirectGuard` (`SEC-05`, `SEC-06`).
public struct HTTPDownloader: Sendable {
    public var maxAttempts: Int
    public var retryDelay: Duration
    private let makeConfiguration: @Sendable () -> URLSessionConfiguration
    private let enforceHTTPSPolicy: Bool

    public init(
        maxAttempts: Int = 4,
        retryDelay: Duration = .seconds(2),
        enforceHTTPSPolicy: Bool = true,
        configuration: @escaping @Sendable () -> URLSessionConfiguration = { .tortoiseDefault }
    ) {
        self.maxAttempts = maxAttempts
        self.retryDelay = retryDelay
        self.enforceHTTPSPolicy = enforceHTTPSPolicy
        self.makeConfiguration = configuration
    }

    @discardableResult
    public func download(
        _ url: URL,
        to destination: URL,
        expectedSize: Int64?,
        progress: @escaping @Sendable (Int64) -> Void = { _ in }
    ) async throws -> Int64 {
        if enforceHTTPSPolicy && !OctoIsolation.isAllowedHTTPSDownload(url) {
            throw TortoiseNetworkError.blockedOrInsecureURL(url)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let part = destination.appendingPathExtension("part")
        var attempt = 0
        while true {
            attempt += 1
            let partial = SafeFileInfo(lstatAt: part)
            if let partial, !partial.isRegularFile { throw SafeFSError.invalidPath(part.lastPathComponent) }
            var have = partial?.size ?? 0
            if let expectedSize, have > expectedSize {
                try? fm.removeItem(at: part)
                have = 0
            }
            do {
                if have == 0 || have != expectedSize {
                    progress(have)
                    try await transfer(url, into: part, resumingAt: have, expectedSize: expectedSize, progress: progress)
                }
                let size = SafeFileInfo(lstatAt: part)?.size ?? 0
                if let expectedSize, size != expectedSize {
                    try? fm.removeItem(at: part)
                    throw TortoiseNetworkError.sizeMismatch(url, expected: expectedSize, actual: size)
                }
                try SafeFS.atomicReplace(from: part, to: destination)
                return size
            } catch let failure as AttemptFailure {
                switch failure {
                case .rangeNotSatisfiable where attempt < maxAttempts:
                    try? fm.removeItem(at: part)
                case .transient where attempt < maxAttempts:
                    try await Task.sleep(for: retryDelay * attempt)
                default:
                    throw failure.surfaced
                }
            }
        }
    }

    private func transfer(
        _ url: URL,
        into part: URL,
        resumingAt offset: Int64,
        expectedSize: Int64?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        var request = URLRequest(url: url)
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let delegate = StreamingDelegate(
            part: part,
            resumeOffset: offset,
            expectedSize: expectedSize,
            enforceHTTPSPolicy: enforceHTTPSPolicy,
            progress: progress
        )
        let session = URLSession(configuration: makeConfiguration(), delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                delegate.start(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

private enum AttemptFailure: Error {
    case transient(any Error)
    case fatal(any Error)
    case rangeNotSatisfiable

    var surfaced: any Error {
        switch self {
        case .transient(let error), .fatal(let error): error
        case .rangeNotSatisfiable: TortoiseNetworkError.unexpectedResponse("the server refused to resume the download")
        }
    }

    static func classify(_ error: any Error) -> AttemptFailure {
        guard let urlError = error as? URLError else { return .transient(error) }
        switch urlError.code {
        case .badURL, .unsupportedURL, .userAuthenticationRequired, .noPermissionsToReadFile,
             .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected, .clientCertificateRequired:
            return .fatal(TortoiseNetworkError.from(urlError))
        default:
            return .transient(TortoiseNetworkError.from(urlError))
        }
    }
}

private final class StreamingDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, any Error>?
    private var handle: FileHandle?
    private var written: Int64 = 0
    private var reported: Int64 = 0
    private var failure: AttemptFailure?

    private let part: URL
    private let resumeOffset: Int64
    private let expectedSize: Int64?
    private let enforceHTTPSPolicy: Bool
    private let progress: @Sendable (Int64) -> Void

    init(part: URL, resumeOffset: Int64, expectedSize: Int64?, enforceHTTPSPolicy: Bool, progress: @escaping @Sendable (Int64) -> Void) {
        self.part = part
        self.resumeOffset = resumeOffset
        self.expectedSize = expectedSize
        self.enforceHTTPSPolicy = enforceHTTPSPolicy
        self.progress = progress
    }

    func start(_ continuation: CheckedContinuation<Void, any Error>) {
        lock.withLock { self.continuation = continuation }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if enforceHTTPSPolicy {
            guard let target = request.url, OctoIsolation.isAllowedHTTPSDownload(target) else {
                lock.withLock {
                    if let target = request.url {
                        failure = .fatal(TortoiseNetworkError.blockedOrInsecureURL(target))
                    }
                }
                completionHandler(nil)
                return
            }
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            let start = try startOffset(for: response)
            let descriptor = part.withUnsafeFileSystemRepresentation { path -> Int32 in
                guard let path else { return -1 }
                return open(path, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
            }
            guard descriptor >= 0 else { throw SafeFSError.invalidPath(part.lastPathComponent) }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            var info = stat()
            guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, start == 0 || info.st_size == start else {
                throw SafeFSError.invalidPath(part.lastPathComponent)
            }
            try handle.truncate(atOffset: UInt64(start))
            try handle.seek(toOffset: UInt64(start))
            lock.withLock {
                self.handle = handle
                written = start
                reported = start
            }
            completionHandler(.allow)
        } catch {
            lock.withLock { failure = error as? AttemptFailure ?? .fatal(error) }
            completionHandler(.cancel)
        }
    }

    private func startOffset(for response: URLResponse) throws -> Int64 {
        guard let http = response as? HTTPURLResponse, let url = http.url else {
            throw AttemptFailure.fatal(TortoiseNetworkError.unexpectedResponse("not an HTTP response"))
        }
        switch http.statusCode {
        case 200:
            return 0
        case 206:
            guard let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                  Self.rangeStart(of: contentRange) == resumeOffset
            else { throw AttemptFailure.rangeNotSatisfiable }
            return resumeOffset
        case 416:
            throw AttemptFailure.rangeNotSatisfiable
        case 408, 425, 429, 500...599:
            throw AttemptFailure.transient(TortoiseNetworkError.httpStatus(http.statusCode, url))
        default:
            throw AttemptFailure.fatal(TortoiseNetworkError.httpStatus(http.statusCode, url))
        }
    }

    static func rangeStart(of contentRange: String) -> Int64? {
        let parts = contentRange.split(separator: " ", maxSplits: 1)
        guard parts.count == 2, parts[0].lowercased() == "bytes" else { return nil }
        return parts[1].split(separator: "-").first.flatMap { Int64($0) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let report: Int64? = lock.withLock {
            guard failure == nil, let handle else { return nil }
            do {
                try handle.write(contentsOf: data)
            } catch {
                failure = .fatal(error)
                dataTask.cancel()
                return nil
            }
            written += Int64(data.count)
            if let expectedSize, written > expectedSize, let url = dataTask.originalRequest?.url {
                failure = .fatal(TortoiseNetworkError.sizeMismatch(url, expected: expectedSize, actual: written))
                dataTask.cancel()
                return nil
            }
            guard written - reported >= 1 << 20 else { return nil }
            reported = written
            return written
        }
        if let report { progress(report) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, failure, handle, written) = lock.withLock {
            defer {
                self.continuation = nil
                self.handle = nil
            }
            return (self.continuation, self.failure, self.handle, self.written)
        }
        if let handle {
            try? handle.synchronize()
            try? handle.close()
            progress(written)
        }
        guard let continuation else { return }
        if let failure {
            continuation.resume(throwing: failure)
        } else if let error {
            if (error as? URLError)?.code == .cancelled {
                continuation.resume(throwing: CancellationError())
            } else {
                continuation.resume(throwing: AttemptFailure.classify(error))
            }
        } else {
            continuation.resume()
        }
    }
}
