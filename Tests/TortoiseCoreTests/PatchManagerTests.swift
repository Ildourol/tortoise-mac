import CryptoKit
import Foundation
import Testing
@testable import TortoiseCore

@Suite("Phase 4 — Generic Custom MPQ PatchManager")
struct PatchManagerTests {

    private func makeMPQData(_ payload: String = "custom-mpq-body", userDataMagic: Bool = false) -> Data {
        var data = Data([0x4D, 0x50, 0x51, userDataMagic ? 0x1B : 0x1A])
        data.append(Data(payload.utf8))
        return data
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).hexString
    }

    @Test("Zero default MPQs and zero OctoWoW or Project Reforged URLs")
    func zeroDefaultsAndZeroOctoOrReforged() throws {
        #expect(PatchManager.defaultPatches.isEmpty)
        #expect(PatchManager.defaultRepositories.isEmpty)

        let client = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: client) }
        try TestSupport.makeSyntheticClient(in: client)

        let listed = PatchManager.listPatches(in: client)
        #expect(listed.allSatisfy { $0.record == nil })
        #expect(!listed.contains { $0.filename.lowercased() == "patch-o.mpq" })
        #expect((try PatchManager.loadRecords(in: client)).isEmpty)
    }

    @Test("Base-client archives from IntegrityManifest cannot be overwritten, disabled, or removed")
    func baseClientArchiveProtection() throws {
        let client = try TestSupport.makeTempDirectory()
        let srcDir = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try TestSupport.makeSyntheticClient(in: client)
        let manifest = try IntegrityManifest.generate(for: client, sourceDescription: "synthetic")
        try manifest.save(to: client)

        let listed = PatchManager.listPatches(in: client)
        let byName = Dictionary(uniqueKeysWithValues: listed.map { ($0.filename.lowercased(), $0) })
        #expect(byName["base.mpq"]?.isBaseClientProtected == true)
        #expect(byName["patch-6.mpq"]?.isBaseClientProtected == true)
        #expect(byName["patch-7.mpq"]?.isBaseClientProtected == true)

        let replacementMPQ = try TestSupport.writeFile("replacement.mpq", content: makeMPQData("evil"), in: srcDir)

        for protectedName in ["patch-6.mpq", "patch-7.mpq", "PATCH-6.MPQ"] {
            #expect(throws: PatchManagerError.protectedBaseFile(protectedName)) {
                _ = try PatchManager.importLocalPatch(from: replacementMPQ, filename: protectedName, in: client)
            }
            #expect(throws: PatchManagerError.protectedBaseFile(protectedName)) {
                try PatchManager.setEnabled(false, filename: protectedName, in: client)
            }
            #expect(throws: PatchManagerError.protectedBaseFile(protectedName)) {
                _ = try PatchManager.remove(filename: protectedName, in: client)
            }
        }

        // base.MPQ is rejected both as invalid patch-<slug>.mpq and as protected.
        #expect(throws: PatchManagerError.self) {
            _ = try PatchManager.importLocalPatch(from: replacementMPQ, filename: "base.MPQ", in: client)
        }
        #expect(PatchManager.isProtectedTarget("base.MPQ", in: client))
        #expect(PatchManager.isProtectedTarget("WoW.exe", in: client))
        #expect(PatchManager.isProtectedTarget("realmlist.wtf", in: client))
        #expect(PatchManager.isProtectedTarget("WTF/Config.wtf", in: client))
        #expect(PatchManager.isProtectedTarget("dlls.txt", in: client))
    }

    @Test("Rejects non-MPQ magic bytes, traversal filenames, symlinks, and case-insensitive duplicates")
    func rejectsUnsafeInputsAndCollisions() throws {
        let client = try TestSupport.makeTempDirectory()
        let srcDir = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try TestSupport.makeSyntheticClient(in: client)

        // Non-MPQ magic bytes
        let notMPQ = try TestSupport.writeFile("fake.mpq", content: Data("NOT_AN_MPQ_ARCHIVE".utf8), in: srcDir)
        #expect(!PatchManager.isMPQFile(at: notMPQ))
        #expect(throws: PatchManagerError.notAnMPQ("fake.mpq")) {
            _ = try PatchManager.importLocalPatch(from: notMPQ, filename: "patch-a.mpq", in: client)
        }

        // Valid MPQ\x1B user-data magic is accepted by isMPQFile
        let validMPQ = try TestSupport.writeFile("good.mpq", content: makeMPQData("ok", userDataMagic: true), in: srcDir)
        #expect(PatchManager.isMPQFile(at: validMPQ))

        // Path traversal & invalid patch filenames
        let badNames = [
            "../patch-a.mpq",
            "Data/patch-a.mpq",
            "patch-a.mpq/../../x",
            "patch-.mpq",
            "patch-a.zip",
            "custom.mpq",
            "patch-con.mpq",
            "patch-a.mpq.disabled",
            "patch-bad space.mpq",
        ]
        for bad in badNames {
            #expect(throws: PatchManagerError.invalidFilename(bad)) {
                _ = try PatchManager.validatePatchFilename(bad)
            }
        }

        // Symlink source rejected
        let symlinkSource = srcDir.appending(path: "link.mpq")
        try FileManager.default.createSymbolicLink(at: symlinkSource, withDestinationURL: validMPQ)
        #expect(!PatchManager.isMPQFile(at: symlinkSource))
        #expect(throws: PatchManagerError.symlinkNotAllowed("link.mpq")) {
            _ = try PatchManager.importLocalPatch(from: symlinkSource, filename: "patch-a.mpq", in: client)
        }

        // Symlink inside Data/ detected and rejected
        let symlinkInData = client.appending(path: "Data/patch-s.mpq")
        try FileManager.default.createSymbolicLink(at: symlinkInData, withDestinationURL: validMPQ)
        #expect(throws: PatchManagerError.symlinkNotAllowed("Data/patch-s.mpq")) {
            _ = try PatchManager.importLocalPatch(from: validMPQ, filename: "patch-s.mpq", in: client)
        }
        let symlinkConflicts = PatchManager.detectConflicts(in: client)
        #expect(symlinkConflicts.contains { $0.kind == .symlinkDetected && $0.patchFilename == "patch-s.mpq" })

        // Duplicate slot (.mpq + .mpq.disabled) rejected
        _ = try TestSupport.writeFile("Data/patch-z.mpq", content: makeMPQData("z1"), in: client)
        _ = try TestSupport.writeFile("Data/patch-z.mpq.disabled", content: makeMPQData("z2"), in: client)
        #expect(throws: PatchManagerError.duplicateSlot("patch-z.mpq")) {
            try PatchManager.setEnabled(false, filename: "patch-z.mpq", in: client)
        }
        let dupConflicts = PatchManager.detectConflicts(in: client)
        #expect(dupConflicts.contains { $0.kind == .duplicateSlot })

        // Case-insensitive slot collision rejected
        _ = try TestSupport.writeFile("Data/patch-K.mpq", content: makeMPQData("k1"), in: client)
        #expect(throws: PatchManagerError.caseInsensitiveCollision(requested: "patch-k.mpq", existing: "patch-K.mpq")) {
            _ = try PatchManager.importLocalPatch(from: validMPQ, filename: "patch-k.mpq", in: client)
        }
    }

    @Test("Local import, enable/disable, conflict detection, remove with backup, and rollback workflow")
    func fullLocalLifecycleAndRollback() throws {
        let client = try TestSupport.makeTempDirectory()
        let srcDir = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: client)
            try? FileManager.default.removeItem(at: srcDir)
        }
        try TestSupport.makeSyntheticClient(in: client)

        let dataA = makeMPQData("patch-a-content")
        let dataB = makeMPQData("patch-b-content")
        let srcA = try TestSupport.writeFile("my-a.mpq", content: dataA, in: srcDir)
        let srcB = try TestSupport.writeFile("my-b.mpq", content: dataB, in: srcDir)

        // Import patch-a and patch-b (patch-b requires patch-a and conflicts with patch-c)
        let recA = try PatchManager.importLocalPatch(
            from: srcA,
            filename: "patch-a.mpq",
            displayName: "Custom A",
            description: "Base custom patch",
            version: "1.0.0",
            in: client
        )
        #expect(recA.sha256 == sha256Hex(dataA))
        #expect(recA.enabled == true)

        _ = try PatchManager.importLocalPatch(
            from: srcB,
            filename: "patch-b.mpq",
            displayName: "Custom B",
            version: "1.0.0",
            requires: ["patch-a.mpq"],
            conflicts: ["patch-c.mpq"],
            in: client
        )
        #expect(PatchManager.detectConflicts(in: client).isEmpty)

        // Disable patch-a -> patch-b should report missingRequirement
        try PatchManager.setEnabled(false, filename: "patch-a.mpq", in: client)
        let disabledList = PatchManager.listPatches(in: client)
        #expect(disabledList.contains { $0.diskFilename == "patch-a.mpq.disabled" && !$0.isEnabled })

        let reqConflicts = PatchManager.detectConflicts(in: client)
        #expect(reqConflicts.contains {
            $0.kind == .missingRequirement && $0.patchFilename == "patch-b.mpq" && $0.relatedFilename == "patch-a.mpq"
        })

        // Re-enable patch-a and import conflicting patch-c -> mutualConflict
        try PatchManager.setEnabled(true, filename: "patch-a.mpq", in: client)
        let srcC = try TestSupport.writeFile("my-c.mpq", content: makeMPQData("patch-c-content"), in: srcDir)
        _ = try PatchManager.importLocalPatch(from: srcC, filename: "patch-c.mpq", in: client)
        let mutual = PatchManager.detectConflicts(in: client)
        #expect(mutual.contains {
            $0.kind == .mutualConflict && $0.patchFilename == "patch-b.mpq" && $0.relatedFilename == "patch-c.mpq"
        })

        // Remove patch-a (creates backup, moves to Trash on macOS) and rollback
        let backup = try PatchManager.remove(filename: "patch-a.mpq", in: client)
        #expect(backup.filename == "patch-a.mpq")
        #expect(backup.sha256 == sha256Hex(dataA))
        #expect(PatchManager.listBackups(in: client).contains { $0.id == backup.id })
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-a.mpq").path(percentEncoded: false)))

        let restored = try PatchManager.rollback(backupID: backup.id, in: client)
        #expect(restored.filename == "patch-a.mpq")
        #expect(restored.sha256 == sha256Hex(dataA))
        #expect(FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-a.mpq").path(percentEncoded: false)))
    }

    @Test("Custom repository entry validation rejects HTTP, OctoWoW, bad SHA-256, and invalid filenames")
    func repositoryEntryValidation() {
        let validSHA = String(repeating: "a", count: 64)
        let badEntries: [PatchRepoEntry] = [
            PatchRepoEntry(
                filename: "patch-x.mpq",
                displayName: "HTTP",
                url: URL(string: "http://example.com/patch-x.mpq")!,
                size: 100,
                sha256: validSHA
            ),
            PatchRepoEntry(
                filename: "patch-o.mpq",
                displayName: "Octo",
                url: URL(string: "https://dl.octowow.st/client/latest/Data/patch-O.mpq")!,
                size: 100,
                sha256: validSHA
            ),
            PatchRepoEntry(
                filename: "patch-x.mpq",
                displayName: "Short SHA",
                url: URL(string: "https://example.com/patch-x.mpq")!,
                size: 100,
                sha256: "abcd"
            ),
            PatchRepoEntry(
                filename: "patch-x.mpq",
                displayName: "Empty SHA",
                url: URL(string: "https://example.com/patch-x.mpq")!,
                size: 100,
                sha256: ""
            ),
            PatchRepoEntry(
                filename: "patch-x.mpq",
                displayName: "Non-hex SHA",
                url: URL(string: "https://example.com/patch-x.mpq")!,
                size: 100,
                sha256: String(repeating: "z", count: 64)
            ),
            PatchRepoEntry(
                filename: "patch-x.mpq",
                displayName: "Zero Size",
                url: URL(string: "https://example.com/patch-x.mpq")!,
                size: 0,
                sha256: validSHA
            ),
            PatchRepoEntry(
                filename: "../evil.mpq",
                displayName: "Traversal",
                url: URL(string: "https://example.com/evil.mpq")!,
                size: 100,
                sha256: validSHA
            ),
        ]

        for entry in badEntries {
            #expect(throws: PatchManagerError.self) {
                try PatchManager.validateRepoEntry(entry)
            }
        }
    }

    @Test("Atomic multi-patch installSet rolls back on staging checksum failure and promotion failure")
    func atomicInstallSetAndRollback() async throws {
        let client = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: client) }
        try TestSupport.makeSyntheticClient(in: client)

        let payload1 = makeMPQData("repo-patch-1")
        let payload2 = makeMPQData("repo-patch-2")
        let url1 = URL(string: "https://patches.example.invalid/patch-r1.mpq")!
        let url2 = URL(string: "https://patches.example.invalid/patch-r2.mpq")!

        PatchStubURLProtocol.register(url1, data: payload1)
        PatchStubURLProtocol.register(url2, data: payload2)
        defer { PatchStubURLProtocol.reset() }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PatchStubURLProtocol.self]
        let downloader = HTTPDownloader(maxAttempts: 1, retryDelay: .milliseconds(1), configuration: { config })

        // 1. Staging failure on second entry: neither patch is promoted.
        let badEntry2 = PatchRepoEntry(
            filename: "patch-r2.mpq",
            displayName: "Repo 2",
            url: url2,
            size: Int64(payload2.count),
            sha256: String(repeating: "0", count: 64)
        )
        let goodEntry1 = PatchRepoEntry(
            filename: "patch-r1.mpq",
            displayName: "Repo 1",
            url: url1,
            size: Int64(payload1.count),
            sha256: sha256Hex(payload1)
        )

        await #expect(throws: PatchManagerError.self) {
            _ = try await PatchManager.installSet([goodEntry1, badEntry2], downloader: downloader, in: client)
        }
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-r1.mpq").path(percentEncoded: false)))
        #expect((try PatchManager.loadRecords(in: client)).isEmpty)

        // 2. Promotion failure on second entry: already-promoted patch-r1.mpq is rolled back!
        let goodEntry2 = PatchRepoEntry(
            filename: "patch-r2.mpq",
            displayName: "Repo 2",
            url: url2,
            size: Int64(payload2.count),
            sha256: sha256Hex(payload2)
        )
        enum SimulatedError: Error { case abortPromotion }

        await #expect(throws: SimulatedError.abortPromotion) {
            _ = try await PatchManager.installSet(
                [goodEntry1, goodEntry2],
                downloader: downloader,
                in: client,
                beforePromote: { entry in
                    if entry.filename == "patch-r2.mpq" {
                        throw SimulatedError.abortPromotion
                    }
                }
            )
        }
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-r1.mpq").path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-r2.mpq").path(percentEncoded: false)))
        #expect((try PatchManager.loadRecords(in: client)).isEmpty)

        // 3. Clean installSet succeeds atomically for both patches.
        let installed = try await PatchManager.installSet([goodEntry1, goodEntry2], downloader: downloader, in: client)
        #expect(installed.count == 2)
        #expect(FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-r1.mpq").path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: client.appending(path: "Data/patch-r2.mpq").path(percentEncoded: false)))
        #expect((try PatchManager.loadRecords(in: client)).count == 2)

        // 4. Cancel after replacing the first managed patch. Recovery runs in the cancelled task.
        let originalRecords = try PatchManager.loadRecords(in: client)
        let replacement = makeMPQData("updated-repo-patch-1")
        PatchStubURLProtocol.register(url1, data: replacement)
        let update = PatchRepoEntry(
            filename: goodEntry1.filename,
            displayName: "Updated Repo 1",
            url: url1,
            size: Int64(replacement.count),
            sha256: sha256Hex(replacement)
        )
        let task = Task {
            try await PatchManager.installSet(
                [update, goodEntry2], downloader: downloader, in: client,
                beforePromote: { entry in
                    if entry.filename == goodEntry2.filename {
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                }
            )
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(try Data(contentsOf: client.appending(path: "Data/patch-r1.mpq")) == payload1)
        #expect(try Data(contentsOf: client.appending(path: "Data/patch-r2.mpq")) == payload2)
        #expect(try PatchManager.loadRecords(in: client) == originalRecords)
    }
}

private final class PatchStubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [URL: Data] = [:]

    static func register(_ url: URL, data: Data) {
        lock.withLock { responses[url] = data }
    }

    static func reset() {
        lock.withLock { responses.removeAll() }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let data = Self.lock.withLock({ Self.responses[url] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Length": "\(data.count)"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
