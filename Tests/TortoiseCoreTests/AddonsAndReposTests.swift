import CryptoKit
import Foundation
import Testing
@testable import TortoiseCore

@Suite("Addons, GitCheckout, FavoriteAddons, and AddonRepositoryStore")
struct AddonsAndReposTests {
    // MARK: - .git symlink rejection & GitCheckout

    @Test("GitCheckout rejects symlinked .git directory and symlinked metadata files")
    func gitSymlinkRejection() throws {
        let root = try TestSupport.makeTempDirectory()
        let outside = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let fm = FileManager.default
        let validCommit = String(repeating: "a", count: 40)

        // 1. .git itself is a symlink -> rejected
        let addon1 = root.appending(path: "Addon1")
        try fm.createDirectory(at: addon1, withIntermediateDirectories: true)
        let outsideGit = outside.appending(path: "real-git")
        try fm.createDirectory(at: outsideGit, withIntermediateDirectories: true)
        _ = try TestSupport.writeFile("config", content: Data("[remote \"origin\"]\n\turl = https://github.com/example/addon.git\n".utf8), in: outsideGit)
        _ = try TestSupport.writeFile("HEAD", content: Data("\(validCommit)\n".utf8), in: outsideGit)
        try fm.createSymbolicLink(at: addon1.appending(path: ".git"), withDestinationURL: outsideGit)
        #expect(GitCheckout(at: addon1) == nil)

        // 2. .git/config is a symlink -> rejected
        let addon2 = root.appending(path: "Addon2")
        let secretConfig = try TestSupport.writeFile("config", content: Data("[remote \"origin\"]\n\turl = https://github.com/example/addon.git\n".utf8), in: outside)
        try fm.createDirectory(at: addon2.appending(path: ".git"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: addon2.appending(path: ".git/config"), withDestinationURL: secretConfig)
        _ = try TestSupport.writeFile(".git/HEAD", content: Data("\(validCommit)\n".utf8), in: addon2)
        #expect(GitCheckout(at: addon2) == nil)

        // 3. .git/HEAD is a symlink -> commit/branch not read from symlink
        let addon3 = root.appending(path: "Addon3")
        _ = try TestSupport.writeFile(".git/config", content: Data("[remote \"origin\"]\n\turl = https://github.com/example/addon.git\n".utf8), in: addon3)
        let outsideHead = try TestSupport.writeFile("HEAD", content: Data("ref: refs/heads/main\n".utf8), in: outside)
        try fm.createSymbolicLink(at: addon3.appending(path: ".git/HEAD"), withDestinationURL: outsideHead)
        let checkout3 = GitCheckout(at: addon3)
        #expect(checkout3 != nil)
        #expect(checkout3?.branch == nil)
        #expect(checkout3?.commit == nil)

        // 4. .git/refs/heads/main is a symlink -> loose ref rejected
        let addon4 = root.appending(path: "Addon4")
        _ = try TestSupport.writeFile(".git/config", content: Data("[remote \"origin\"]\n\turl = https://github.com/example/addon.git\n".utf8), in: addon4)
        _ = try TestSupport.writeFile(".git/HEAD", content: Data("ref: refs/heads/main\n".utf8), in: addon4)
        try fm.createDirectory(at: addon4.appending(path: ".git/refs/heads"), withIntermediateDirectories: true)
        let outsideRef = try TestSupport.writeFile("main-ref", content: Data("\(validCommit)\n".utf8), in: outside)
        try fm.createSymbolicLink(at: addon4.appending(path: ".git/refs/heads/main"), withDestinationURL: outsideRef)
        let checkout4 = GitCheckout(at: addon4)
        #expect(checkout4?.branch == "main")
        #expect(checkout4?.commit == nil)

        // 5. .git/packed-refs is a symlink -> packed-refs rejected
        let addon5 = root.appending(path: "Addon5")
        _ = try TestSupport.writeFile(".git/config", content: Data("[remote \"origin\"]\n\turl = https://github.com/example/addon.git\n".utf8), in: addon5)
        _ = try TestSupport.writeFile(".git/HEAD", content: Data("ref: refs/heads/main\n".utf8), in: addon5)
        let outsidePacked = try TestSupport.writeFile("packed-refs", content: Data("\(validCommit) refs/heads/main\n".utf8), in: outside)
        try fm.createSymbolicLink(at: addon5.appending(path: ".git/packed-refs"), withDestinationURL: outsidePacked)
        let checkout5 = GitCheckout(at: addon5)
        #expect(checkout5?.commit == nil)

        // 6. .git/index is a symlink -> GitIndex & LocalChanges reject it
        let addon6 = root.appending(path: "Addon6")
        try fm.createDirectory(at: addon6.appending(path: ".git"), withIntermediateDirectories: true)
        let validIndex = makeMinimalGitIndex()
        let outsideIndex = try TestSupport.writeFile("index", content: validIndex, in: outside)
        try fm.createSymbolicLink(at: addon6.appending(path: ".git/index"), withDestinationURL: outsideIndex)
        #expect(GitIndex(contentsOf: addon6.appending(path: ".git/index")) == nil)
        #expect(LocalChanges(of: addon6) == nil)
    }

    @Test("GitCheckout.isUsableBranch validates safe branch names")
    func usableBranchValidation() {
        #expect(GitCheckout.isUsableBranch("main"))
        #expect(GitCheckout.isUsableBranch("feature/turtle-1.18"))
        #expect(GitCheckout.isUsableBranch("v1.2+build_3"))

        let invalid = [
            "",
            "-u",
            "--upload-pack=evil",
            "/main",
            "main/",
            "main.",
            "a..b",
            "a//b",
            "branch with spaces",
            "branch\nnewline",
            String(repeating: "a", count: 201),
        ]
        for branch in invalid {
            #expect(!GitCheckout.isUsableBranch(branch))
        }
    }

    // MARK: - Multi-interface .toc & Bounded Reads

    @Test("Multi-interface .toc parsing handles comma-separated and repeated Interface headers")
    func multiInterfaceTocParsing() throws {
        let root = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        // Comma-separated
        let parsed = AddonMetadata.parseInterfaces("11200, 11302 , 11200, 11800")
        #expect(parsed == ["11200", "11302", "11800"])
        #expect(AddonMetadata.isCompatible(interfaces: parsed, targetInterfaces: ["11200"]))
        #expect(AddonMetadata.isCompatible(interfaces: ["11302", "11800"], targetInterfaces: ["11800"]))
        #expect(!AddonMetadata.isCompatible(interfaces: ["11302"], targetInterfaces: ["11200"]))

        // Repeated ## Interface: headers in a .toc file
        let tocContent = """
        ## Interface: 11302
        ## Interface: 11200
        ## Title: |cff00ff00Multi|rAddon
        ## Notes: Supports multiple clients
        """
        _ = try TestSupport.writeFile("Interface/AddOns/MultiAddon/MultiAddon.toc", content: Data(tocContent.utf8), in: root)
        let installed = Addons.installed(in: root)
        #expect(installed.count == 1)
        let addon = try #require(installed.first)
        #expect(addon.title == "MultiAddon")
        #expect(addon.interfaces == ["11302", "11200"])
        #expect(addon.isCompatible(with: ["11200"]))
        #expect(addon.isCompatible(with: ["11302"]))
        #expect(!addon.isCompatible(with: ["11400"]))
    }

    @Test("Bounded .toc read rejects files over 256 KiB and symlinks")
    func boundedTocRead() throws {
        let root = try TestSupport.makeTempDirectory()
        let outside = try TestSupport.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }

        // Exactly 256 KiB -> accepted
        let header = "## Title: ExactLimit\n"
        let exactPadding = String(repeating: " ", count: Int(Addons.maxTocBytes) - header.utf8.count)
        let exactURL = try TestSupport.writeFile("Exact.toc", content: Data((header + exactPadding).utf8), in: root)
        #expect(Addons.tocFields(at: exactURL)?["Title"] == "ExactLimit")

        // 256 KiB + 1 byte -> rejected
        let overURL = try TestSupport.writeFile("Over.toc", content: Data((header + exactPadding + "x").utf8), in: root)
        #expect(Addons.tocFields(at: overURL) == nil)

        // Symlink .toc -> rejected
        let targetToc = try TestSupport.writeFile("Real.toc", content: Data("## Title: Symlinked\n".utf8), in: outside)
        let linkToc = root.appending(path: "Link.toc")
        try FileManager.default.createSymbolicLink(at: linkToc, withDestinationURL: targetToc)
        #expect(Addons.tocFields(at: linkToc) == nil)
    }

    // MARK: - OctoWoW-exclusive warning & HTTPS-only validation

    @Test("OctoWoW-exclusive flag warns without blocking local inspection")
    func octoExclusiveWarning() {
        let octoEntry = CatalogAddon(
            name: "OctoHelper",
            git: "https://git.octowow.st/git/octo/OctoHelper.git",
            toc: ["Title": "OctoHelper", "Notes": "Requires OctoLogin"],
            description: "OctoWoW helper"
        )
        #expect(octoEntry.isOctoExclusive)
        #expect(octoEntry.octoExclusiveWarnings.count == 2)

        let cleanEntry = CatalogAddon(
            name: "pfQuest",
            git: "https://github.com/shagu/pfQuest.git",
            toc: ["Title": "pfQuest", "Interface": "11200"]
        )
        #expect(!cleanEntry.isOctoExclusive)
        #expect(cleanEntry.octoExclusiveWarnings.isEmpty)
    }

    @Test("HTTPS-only validation blocks http, octowow.st, and non-HTTPS README images")
    func httpsOnlyAndReadmeImages() {
        #expect(Addons.usableAddress("http://github.com/example/addon.git") == nil)
        #expect(Addons.usableAddress("https://git.octowow.st/git/octo/addon.git") == nil)
        #expect(Addons.usableAddress("https://github.com/noinstances/octomac.git") == nil)
        #expect(Addons.usableAddress("--upload-pack=evil") == nil)
        #expect(Addons.usableAddress("https://user:pass@github.com/example/addon.git") == nil)
        #expect(Addons.usableAddress("https://github.com/example/addon.git") == "https://github.com/example/addon.git")

        let base = URL(string: "https://raw.githubusercontent.com/example/addon/main/")!
        #expect(AddonReadmes.picture("http://example.com/img.png", base: base) == nil)
        #expect(AddonReadmes.picture("https://octowow.st/img.png", base: base) == nil)
        #expect(
            AddonReadmes.picture("https://github.com/example/addon/blob/main/preview.png", base: base)
                == URL(string: "https://raw.githubusercontent.com/example/addon/main/preview.png")
        )
        #expect(
            AddonReadmes.picture("images/shot.png", base: base)
                == URL(string: "https://raw.githubusercontent.com/example/addon/main/images/shot.png")
        )
    }

    // MARK: - FavoriteAddon & Canonical Repo Matching

    @Test("FavoriteAddon rejects embedded credentials, control chars, and invalid branches")
    func favoriteCredentialAndBranchRejection() {
        #expect(FavoriteAddon(gitURL: "https://user:pass@github.com/example/addon.git") == nil)
        #expect(FavoriteAddon(gitURL: "https://token@github.com/example/addon.git") == nil)
        #expect(FavoriteAddon(gitURL: "https://github.com/example/addon.git\u{0007}") == nil)
        #expect(FavoriteAddon(gitURL: "http://github.com/example/addon.git") == nil)
        #expect(FavoriteAddon(gitURL: "https://github.com/example/addon.git", branch: "-bad") == nil)
        #expect(FavoriteAddon(gitURL: "https://github.com/example/addon.git", branch: "../evil") == nil)

        let valid = FavoriteAddon(gitURL: "https://github.com/example/MyAddon.git", branch: "main")
        #expect(valid != nil)
        #expect(valid?.title == "MyAddon")
        #expect(valid?.branch == "main")
    }

    @Test("Canonical repository matching normalizes URLs with configurable hostAliases")
    func canonicalRepoMatching() {
        let a = "https://www.github.com/Shagu/pfQuest.git/"
        let b = "git@github.com:shagu/pfQuest"
        #expect(FavoriteAddon.repositoryKey(a) == "github.com/shagu/pfquest")
        #expect(FavoriteAddon.repositoryKey(b) == "github.com/shagu/pfquest")
        #expect(Addons.matchesRepository(a, b))

        // No hardcoded octowow.st alias by default
        #expect(
            FavoriteAddon.repositoryKey("https://octowow.st/git/a/b")
                != FavoriteAddon.repositoryKey("https://git.octowow.st/git/a/b")
        )

        // Configurable hostAliases works when explicitly provided
        let aliases = ["mirror.example.org": "git.example.org"]
        #expect(
            Addons.matchesRepository(
                "https://mirror.example.org/team/addon.git",
                "https://git.example.org/team/addon",
                hostAliases: aliases
            )
        )
    }

    // MARK: - AddonRepositoryStore & Per-Catalog Error Isolation

    @Test("AddonRepositoryStore persists repos, loads local JSON, fetches HTTPS JSON, and isolates errors")
    func repositoryStoreAndErrorIsolation() async throws {
        let dir = try TestSupport.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeFile = dir.appending(path: "addon-repos.json")
        let store = AddonRepositoryStore(fileURL: storeFile)

        // Empty by default (zero OctoWoW defaults)
        #expect(try store.load().isEmpty)

        // Rejects http://, embedded credentials, and octowow.st
        #expect(throws: AddonError.self) {
            _ = try AddonRepositoryConfig(name: "Insecure", url: URL(string: "http://example.com/addons.json")!)
        }
        #expect(throws: AddonError.self) {
            _ = try AddonRepositoryConfig(name: "Creds", url: URL(string: "https://u:p@example.com/addons.json")!)
        }
        #expect(throws: AddonError.self) {
            _ = try AddonRepositoryConfig(name: "Blocked", url: URL(string: "https://octowow.st/api/addons.json")!)
        }

        // Local file:// JSON catalog
        let localCatalogData = Data("""
        [
          {
            "name": "LocalAddon",
            "git": "https://github.com/example/LocalAddon.git",
            "toc": { "Title": "LocalAddon", "Interface": "11200" }
          }
        ]
        """.utf8)
        let localURL = try TestSupport.writeFile("local-catalog.json", content: localCatalogData, in: dir)

        let localRepo = try AddonRepositoryConfig(id: "local", name: "Local Catalog", url: localURL, isEnabled: true)
        let goodHTTPSURL = URL(string: "https://catalog.example.invalid/addons.json")!
        let badHTTPSURL = URL(string: "https://broken.example.invalid/addons.json")!
        let disabledURL = URL(string: "https://disabled.example.invalid/addons.json")!

        let goodRepo = try AddonRepositoryConfig(id: "good-https", name: "Good HTTPS", url: goodHTTPSURL, isEnabled: true)
        let badRepo = try AddonRepositoryConfig(id: "bad-https", name: "Bad HTTPS", url: badHTTPSURL, isEnabled: true)
        let disabledRepo = try AddonRepositoryConfig(id: "disabled", name: "Disabled", url: disabledURL, isEnabled: false)

        try store.save([localRepo, goodRepo, badRepo, disabledRepo])
        let loaded = try store.load()
        #expect(loaded.count == 4)

        try store.setEnabled(id: "disabled", isEnabled: false)

        // Stubbed offline URLSession
        let remotePayload = Data("""
        [
          {
            "name": "RemoteAddon",
            "git": "https://codeberg.org/example/RemoteAddon.git",
            "toc": { "Title": "RemoteAddon", "Interface": "11200" }
          }
        ]
        """.utf8)

        StubAddonURLProtocol.setHandler { request in
            guard let url = request.url else { throw URLError(.badURL) }
            if url == goodHTTPSURL {
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, remotePayload)
            }
            if url == badHTTPSURL {
                let resp = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (resp, Data("Service Unavailable".utf8))
            }
            throw URLError(.cannotFindHost)
        }
        defer { StubAddonURLProtocol.setHandler(nil) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubAddonURLProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let result = await store.fetchAllCatalogs(session: session)
        #expect(result.addons.map(\.name) == ["LocalAddon", "RemoteAddon"])
        #expect(result.errorsByRepoID.count == 1)
        #expect(result.errorsByRepoID["bad-https"] != nil)
        #expect(result.errorsByRepoID["disabled"] == nil)
    }

    // MARK: - Helpers

    private func makeMinimalGitIndex() -> Data {
        var bytes = [UInt8](Array("DIRC".utf8))
        bytes += [0, 0, 0, 2] // version 2
        bytes += [0, 0, 0, 0] // 0 entries
        let sha1 = Array(Insecure.SHA1.hash(data: bytes))
        bytes += sha1
        return Data(bytes)
    }
}

private final class StubAddonURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ newHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.withLock { handler = newHandler }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let current = Self.lock.withLock { Self.handler }
        guard let current else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try current(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Test("Starter catalog is available offline and branch substitutions cannot use the snapshot")
func starterCatalog() {
    #expect(StarterAddon.all.count == 5)
    for addon in StarterAddon.all {
        #expect(addon.entry.toc["Interface"] == "11200")
        #expect(StarterAddon.match(addon.address, branch: nil)?.digest == addon.digest)
        #expect(StarterAddon.match(addon.address, branch: "other") == nil)
        #expect(addon.digest.count == 64)
    }
}

@Test("A local DLL stays untouched and disabling preserves other entries")
func protectedMod() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let mod = CommunityMod.all[0]
    let dll = try TestSupport.writeFile(mod.filename, content: Data([1]), in: dir)
    let list = try TestSupport.writeFile("dlls.txt", content: Data("; mine\r\nClassicAPI.dll\r\nother.dll\r\n".utf8), in: dir)
    #expect(mod.state(in: dir) == .protected)
    try mod.setEnabled(false, in: dir)
    #expect(try String(contentsOf: list, encoding: .utf8) == "; mine\r\nother.dll\r\n")
    #expect(throws: CommunityError.self) { try mod.setEnabled(true, in: dir) }
    #expect(try Data(contentsOf: dll) == Data([1]))
}

@Test("Client tweaks back up settings and leave executable bytes alone")
func clientTweaks() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    try TestSupport.makeSyntheticClient(in: dir)
    let exe = dir.appending(path: "WoW.exe")
    let before = try Data(contentsOf: exe)
    let settings = try Data(contentsOf: ConfigWtf.url(in: dir))
    try ClientTweak.apply("gxVSync", value: "1", in: dir)
    #expect(ConfigWtf.value(of: "gxVSync", in: dir) == "1")
    #expect(try Data(contentsOf: RealmlistManager.originalConfigBackupURL(in: dir)) == settings)
    #expect(try Data(contentsOf: exe) == before)
    #expect(throws: SafeFSError.self) { try ClientTweak.apply("realmList", value: "1", in: dir) }
}

@Test("StarterAddon rejects unknown URLs, non-empty branches, and occupied destinations")
func starterAddonGuards() async throws {
    let addon = StarterAddon.all[0]
    #expect(StarterAddon.match(addon.address + ".git", branch: "")?.digest == addon.digest)
    #expect(StarterAddon.match(addon.address, branch: "dev") == nil)
    #expect(StarterAddon.match("https://github.com/example/UnknownAddon", branch: nil) == nil)

    let root = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(
        at: root.appending(path: "Interface/AddOns/\(addon.name)"),
        withIntermediateDirectories: true
    )
    await #expect(throws: CommunityError.occupied) {
        try await addon.install(in: root)
    }
}

@Test("CommunityMod enforces integrity, symlink protection, NUL-byte dlls.txt rejection, and restore guards")
func communityModGuards() throws {
    let dir = try TestSupport.makeTempDirectory()
    let outside = try TestSupport.makeTempDirectory()
    defer {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.removeItem(at: outside)
    }
    let mod = CommunityMod.all[0] // ClassicAPI

    // Missing DLL
    #expect(mod.state(in: dir) == .missing)
    #expect(!mod.canRestore(in: dir))
    #expect(throws: CommunityError.integrity) { try mod.setEnabled(true, in: dir) }
    #expect(throws: CommunityError.integrity) { try mod.restore(in: dir) }

    // Symlinked DLL -> .protected
    let realDLL = try TestSupport.writeFile("real.dll", content: Data([1, 2, 3]), in: outside)
    let linkedDLL = dir.appending(path: mod.filename)
    try FileManager.default.createSymbolicLink(at: linkedDLL, withDestinationURL: realDLL)
    #expect(mod.state(in: dir) == .protected)
    #expect(throws: CommunityError.integrity) { try mod.setEnabled(true, in: dir) }

    // Arbitrary regular file -> .protected
    try FileManager.default.removeItem(at: linkedDLL)
    _ = try TestSupport.writeFile(mod.filename, content: Data([9, 8, 7]), in: dir)
    #expect(mod.state(in: dir) == .protected)

    // dlls.txt with NUL byte -> .unsafeList
    _ = try TestSupport.writeFile("dlls.txt", content: Data("ClassicAPI.dll\0\r\n".utf8), in: dir)
    #expect(throws: CommunityError.unsafeList) { _ = try mod.active(in: dir) }
    #expect(throws: CommunityError.unsafeList) { try mod.setEnabled(false, in: dir) }

    // Valid dlls.txt listing the mod -> restore throws .enabled
    _ = try TestSupport.writeFile("dlls.txt", content: Data("\(mod.filename)\r\n".utf8), in: dir)
    #expect(try mod.active(in: dir))
    #expect(throws: CommunityError.enabled) { try mod.restore(in: dir) }
}

@Test("ClientTweak applies all 5 allowlisted keys, rejects invalid values, and creates missing Config.wtf")
func clientTweakAllowlistAndCreation() throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }

    let allowlisted = ["gxVSync", "gxTripleBuffer", "hardwareCursor", "cameraSmoothStyle", "showGameTips"]
    for key in allowlisted {
        try ClientTweak.apply(key, value: "1", in: dir)
        #expect(ConfigWtf.value(of: key, in: dir) == "1")
        try ClientTweak.apply(key, value: "0", in: dir)
        #expect(ConfigWtf.value(of: key, in: dir) == "0")
    }

    #expect(throws: SafeFSError.self) {
        try ClientTweak.apply("gxVSync", value: "2", in: dir)
    }
    #expect(ConfigWtf.value(of: "gxVSync", in: dir) == "0")
}

@Test("Symlinks inside addon directories are ignored by Addons.installed and rejected by SafeFS")
func addonDirectorySymlinkRejection() throws {
    let root = try TestSupport.makeTempDirectory()
    let outside = try TestSupport.makeTempDirectory()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }

    let addonsDir = root.appending(path: "Interface/AddOns")
    try FileManager.default.createDirectory(at: addonsDir, withIntermediateDirectories: true)

    // Symlinked addon folder is ignored by Addons.installed
    let outsideAddon = outside.appending(path: "ExternalAddon")
    _ = try TestSupport.writeFile("ExternalAddon.toc", content: Data("## Title: External\n".utf8), in: outsideAddon)
    try FileManager.default.createSymbolicLink(at: addonsDir.appending(path: "ExternalAddon"), withDestinationURL: outsideAddon)
    #expect(Addons.installed(in: root).isEmpty)

    // Symlinked subdirectory inside a regular addon folder is rejected by SafeFS
    let realAddon = addonsDir.appending(path: "RealAddon")
    _ = try TestSupport.writeFile("RealAddon.toc", content: Data("## Title: RealAddon\n".utf8), in: realAddon)
    let outsideSub = outside.appending(path: "sub")
    _ = try TestSupport.writeFile("file.lua", content: Data("-- lua\n".utf8), in: outsideSub)
    try FileManager.default.createSymbolicLink(at: realAddon.appending(path: "sub"), withDestinationURL: outsideSub)
    #expect(throws: SafeFSError.self) {
        _ = try SafeFS.containedURL(for: "Interface/AddOns/RealAddon/sub/file.lua", in: root)
    }
}

@Test("Live community downloads in a disposable client", .enabled(if: ProcessInfo.processInfo.environment["TORTOISE_LIVE_COMMUNITY"] == "1"))
func liveCommunity() async throws {
    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    for addon in StarterAddon.all {
        try await addon.install(in: dir)
        #expect(Addons.installed(in: dir).contains { $0.folder == addon.name && $0.hasToc })
    }
    for mod in CommunityMod.all.reversed() {
        try await mod.install(in: dir)
        #expect(try !mod.active(in: dir))
        try mod.setEnabled(true, in: dir)
        #expect(try mod.active(in: dir))
    }
    #expect(DllsTxt.load(from: dir).activeEntries.last == "lexara112.dll")
}

@Test("CommunityMod normalizes dlls.txt comments, paths, and missing .dll suffix")
func communityModDllsTxtNormalization() throws {
    #expect(CommunityMod.normalizedModName("ClassicAPI.dll ; comment") == "classicapi")
    #expect(CommunityMod.normalizedModName("mods/ClassicAPI # inline") == "classicapi")
    #expect(CommunityMod.normalizedModName("./mods\\libSiliconPatch.dll") == "libsiliconpatch")
    #expect(CommunityMod.normalizedModName("; lexara112.dll") == "")

    let dir = try TestSupport.makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let classicAPI = CommunityMod.all[0]
    _ = try TestSupport.writeFile(
        "dlls.txt",
        content: Data("mods/ClassicAPI # inline comment\r\nother.dll\r\n".utf8),
        in: dir
    )
    #expect(try classicAPI.active(in: dir))
    try classicAPI.setEnabled(false, in: dir)
    #expect(try !classicAPI.active(in: dir))
}

@Test("StarterAddon.match normalizes case and trailing slashes")
func starterAddonCaseAndSlashNormalization() {
    let addon = StarterAddon.all[0]
    let upper = "HTTPS://GitHub.com/SHAGU/\(addon.name.uppercased())/"
    let upperGit = "https://github.com/Shagu/\(addon.name.lowercased()).GIT///"
    #expect(StarterAddon.match(upper, branch: nil)?.digest == addon.digest)
    #expect(StarterAddon.match(upperGit, branch: "")?.digest == addon.digest)
}

@Test("FavoriteAddon init(from:) rejects http, leading dash, and blocked OctoWoW URLs")
func favoriteAddonDecoderSecurity() throws {
    let json = """
    [
      { "git": "http://github.com/example/Insecure", "title": "Insecure" },
      { "git": "--upload-pack=evil", "title": "Dash" },
      { "git": "https://git.octowow.st/git/octo/Blocked.git", "title": "Octo" },
      { "git": "https://github.com/example/ValidAddon.git", "title": "Valid" }
    ]
    """
    let loaded = FavoriteAddon.list(from: Data(json.utf8))
    #expect(loaded.count == 1)
    #expect(loaded.first?.git == "https://github.com/example/ValidAddon.git")
}

@Test("AddonReadmes rejects unusable branch names before network access")
func addonReadmesInvalidBranch() async {
    let repo = AddonRepository.gitlab(host: "gitlab.com", path: "owner/addon")
    await #expect(throws: AddonError.self) {
        _ = try await AddonReadmes.fetch(for: repo, branch: "../evil")
    }
    await #expect(throws: AddonError.self) {
        _ = try await AddonReadmes.codeberg(owner: "owner", name: "addon", branch: "-u")
    }
}
