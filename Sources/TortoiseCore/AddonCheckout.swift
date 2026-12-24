import CryptoKit
import Foundation

/// What a git checkout's own files say about it, read as data.
///
/// Git is never run in an addon folder. Git obeys the hooks and settings it finds in a folder's `.git`,
/// and an addon folder can come from anywhere (a zip someone shared) with a `.git` made to run commands:
/// git's own manual says not to run it in a `.git` from an untrusted source. So the launcher reads what
/// it needs from these files itself, asks the server what's newest, and updates with a fresh copy.
///
/// All `.git` metadata reads use `SafeFileInfo(lstatAt:)` and reject symbolic links.
public struct GitCheckout: Sendable, Equatable {
    /// The `origin` address, as the checkout's config has it.
    public let remote: String
    /// The branch it's on; nil on a bare commit, or with a name the launcher won't hand to git.
    public let branch: String?
    /// The commit it's at (40 hex digits), when that could be read.
    public let commit: String?
    /// A copy `git clone --depth` made that is still at the commit it fetched: its `.git` holds nothing
    /// the server doesn't have.
    public let isPlainShallowCopy: Bool

    public init?(at folder: URL) {
        guard SafeFileInfo(lstatAt: folder)?.isDirectory == true else { return nil }
        let gitDirectory = folder.appending(path: ".git", directoryHint: .isDirectory)
        // A real folder: not a symlink, nor the one-line file a worktree or submodule has.
        guard SafeFileInfo(lstatAt: gitDirectory)?.isDirectory == true,
              let config = Self.text(of: gitDirectory.appending(path: "config"), limit: 1 << 20)
        else {
            return nil
        }

        var inOrigin = false
        var remote: String?
        for line in config.components(separatedBy: .newlines) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[") {
                inOrigin = text == #"[remote "origin"]"#
            } else if inOrigin, text.hasPrefix("url"), let equals = text.firstIndex(of: "=") {
                remote = text[text.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            }
        }
        guard let remote, !remote.isEmpty else { return nil }
        self.remote = remote

        let head = Self.text(of: gitDirectory.appending(path: "HEAD"), limit: 4096)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var branch: String?
        var commit: String?
        if head.hasPrefix("ref: refs/heads/") {
            let name = String(head.dropFirst("ref: refs/heads/".count))
            if Self.isUsableBranch(name) {
                branch = name
                commit = Self.commit(ofBranch: name, in: gitDirectory)
            }
        } else if Self.isCommit(head) {
            commit = head.lowercased()
        }
        self.branch = branch
        self.commit = commit

        let shallow = Self.text(of: gitDirectory.appending(path: "shallow"), limit: 1 << 20) ?? ""
        isPlainShallowCopy = commit.map { shallow.split(whereSeparator: \.isNewline).contains(Substring($0)) } ?? false
    }

    /// A branch name the launcher hands to git: plain characters, and nothing git could take for an
    /// option (a name starting with "-") or for a way out of `refs/heads` ("..").
    public static func isUsableBranch(_ name: String) -> Bool {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._/+-")
        return !name.isEmpty && name.count <= 200
            && name.unicodeScalars.allSatisfy(plain.contains)
            && !name.hasPrefix("-") && !name.hasPrefix("/") && !name.hasSuffix("/") && !name.hasSuffix(".")
            && !name.contains("..") && !name.contains("//")
    }

    public static func isCommit(_ text: String) -> Bool {
        text.count == 40 && text.allSatisfy(\.isHexDigit)
    }

    /// Where the branch points: its own file under `refs/heads`, or its line in `packed-refs`.
    /// Rejects symlinks at every intermediate directory (`refs`, `refs/heads`, branch subdirs) and at the ref file.
    private static func commit(ofBranch branch: String, in gitDirectory: URL) -> String? {
        if let looseURL = safeLooseRefURL(branch: branch, in: gitDirectory),
           let loose = text(of: looseURL, limit: 256)?.trimmingCharacters(in: .whitespacesAndNewlines),
           isCommit(loose) {
            return loose.lowercased()
        }
        guard let packed = text(of: gitDirectory.appending(path: "packed-refs"), limit: 8 << 20) else { return nil }
        for line in packed.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") || trimmed.hasPrefix("^") { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1)
            if parts.count == 2, parts[1] == "refs/heads/\(branch)", isCommit(String(parts[0])) {
                return parts[0].lowercased()
            }
        }
        return nil
    }

    /// Resolves `refs/heads/<branch>` component-by-component, returning `nil` if any directory or file is a symlink.
    private static func safeLooseRefURL(branch: String, in gitDirectory: URL) -> URL? {
        let components = ["refs", "heads"] + branch.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.isEmpty else { return nil }
        var current = gitDirectory
        for (index, component) in components.enumerated() {
            guard !component.isEmpty, component != ".", component != ".." else { return nil }
            current = current.appending(path: component)
            guard let info = SafeFileInfo(lstatAt: current) else { return nil }
            if index < components.count - 1 {
                guard info.isDirectory else { return nil }
            } else {
                guard info.isRegularFile else { return nil }
            }
        }
        return current
    }

    /// A small regular file's content; nil when missing, a symlink/non-regular file, or larger than `limit`.
    private static func text(of url: URL, limit: Int64) -> String? {
        guard let info = SafeFileInfo(lstatAt: url),
              info.isRegularFile,
              info.size >= 0,
              info.size <= limit,
              let data = try? Data(contentsOf: url)
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// The files a checkout's index lists (`.git/index`, format versions 2 and 3), read as data: each path
/// with the id of the content it had when it was checked out.
public struct GitIndex: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let path: String
        /// The SHA-1 git gives that content.
        public let id: Data
        public let mode: UInt32

        /// A plain file (not a symbolic link, nor another repository inside this one).
        public var isFile: Bool { mode & 0o170000 == 0o100000 }
    }

    public let entries: [Entry]

    /// Nil for anything but a whole, plain regular-file index: rejects symlinks, newer formats, split indexes,
    /// sparse directory entries, active merges, or corrupt checksums.
    public init?(contentsOf url: URL) {
        guard let info = SafeFileInfo(lstatAt: url),
              info.isRegularFile,
              info.size >= 0,
              info.size <= 256 << 20,
              let data = try? Data(contentsOf: url)
        else { return nil }
        self.init(data)
    }

    public init?(_ data: Data) {
        let bytes = [UInt8](data)
        func int32(_ offset: Int) -> UInt32 {
            UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
        }
        guard bytes.count >= 12 + 20, Array(bytes[0..<4]) == Array("DIRC".utf8) else { return nil }
        let version = int32(4)
        let count = Int(int32(8))
        guard version == 2 || version == 3, count <= 1_000_000 else { return nil }
        // The file ends with the SHA-1 of everything before it (or zeros, where git was told to skip that).
        let end = bytes.count - 20
        let sum = Array(bytes[end...])
        guard sum.allSatisfy({ $0 == 0 }) || sum == Array(Insecure.SHA1.hash(data: bytes[..<end])) else { return nil }

        var offset = 12
        var entries: [Entry] = []
        entries.reserveCapacity(min(count, (end - offset) / 62))
        for _ in 0..<count {
            guard offset + 62 <= end else { return nil }
            let mode = int32(offset + 24)
            let id = Data(bytes[(offset + 40)..<(offset + 60)])
            let flags = UInt16(bytes[offset + 60]) << 8 | UInt16(bytes[offset + 61])
            var nameStart = offset + 62
            if flags & 0x4000 != 0 { // two more bytes of flags (version 3)
                guard version == 3, nameStart + 2 <= end else { return nil }
                nameStart += 2
            }
            var length = Int(flags & 0x0FFF)
            if length == 0x0FFF { // a longer name ends at its NUL
                guard let terminator = bytes[nameStart..<end].firstIndex(of: 0) else { return nil }
                length = terminator - nameStart
            }
            guard nameStart + length < end, let path = String(bytes: bytes[nameStart..<(nameStart + length)], encoding: .utf8), !path.isEmpty
            else { return nil }
            // A stage other than 0 is one side of a merge that isn't finished.
            guard (flags >> 12) & 0x3 == 0 else { return nil }
            entries.append(Entry(path: path, id: id, mode: mode))
            // Entries are padded with NULs to a multiple of eight bytes, with at least one NUL.
            offset += (nameStart + length - offset + 8) & ~7
            guard offset <= end else { return nil }
        }
        // Extensions: a 4-letter name, a size, the data.
        while offset < end {
            guard offset + 8 <= end else { return nil }
            let name = String(decoding: bytes[offset..<(offset + 4)], as: UTF8.self)
            let size = Int(int32(offset + 4))
            guard size >= 0, offset + 8 + size <= end else { return nil }
            // "link": split index; "sdir": sparse directory.
            if name == "link" || name == "sdir" { return nil }
            offset += 8 + size
        }
        self.entries = entries
    }

    /// The id git gives a file's content.
    public static func id(of content: Data) -> Data {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(content.count)\0".utf8))
        hasher.update(data: content)
        return Data(hasher.finalize())
    }
}

/// What a player changed in an installed addon, against what its checkout recorded.
public struct LocalChanges: Sendable, Equatable {
    /// Files of the addon whose content is no longer what was checked out (paths in the folder, sorted).
    public var edited: [String] = []
    /// Files the checkout doesn't know: the player's own (sorted).
    public var added: [String] = []

    /// Nil when the checkout's index can't be read or `.git` is not a real directory, so there's no telling what was changed.
    public init?(of folder: URL) {
        let gitDir = folder.appending(path: ".git", directoryHint: .isDirectory)
        guard SafeFileInfo(lstatAt: folder)?.isDirectory == true,
              SafeFileInfo(lstatAt: gitDir)?.isDirectory == true,
              let index = GitIndex(contentsOf: gitDir.appending(path: "index", directoryHint: .notDirectory))
        else { return nil }
        var tracked: [String: GitIndex.Entry] = [:]
        for entry in index.entries { tracked[Self.key(entry.path)] = entry }
        for (path, isLink) in Self.files(in: folder) {
            guard let entry = tracked[Self.key(path)] else {
                added.append(path)
                continue
            }
            let fileURL = folder.appending(path: path, directoryHint: .notDirectory)
            guard entry.isFile,
                  !isLink,
                  SafeFileInfo(lstatAt: fileURL)?.isRegularFile == true,
                  let content = try? Data(contentsOf: fileURL)
            else { continue }
            if GitIndex.id(of: content) != entry.id, GitIndex.id(of: Self.withUnixLineEndings(content)) != entry.id {
                edited.append(path)
            }
        }
        edited.sort()
        added.sort()
    }

    /// Every file and link under `folder`, outside its `.git`, by its path there. Links are named, never
    /// followed, so nothing outside the folder is ever read.
    public static func files(in folder: URL) -> [(path: String, isLink: Bool)] {
        guard let walker = FileManager.default.enumerator(atPath: folder.path(percentEncoded: false)) else { return [] }
        var found: [(String, Bool)] = []
        while let path = walker.nextObject() as? String {
            let type = walker.fileAttributes?[.type] as? FileAttributeType
            if path == ".git" {
                walker.skipDescendants()
            } else if type == .typeRegular {
                found.append((path, false))
            } else if type == .typeSymbolicLink {
                found.append((path, true))
            }
        }
        return found
    }

    /// One spelling for a path, as the disk has it: upper and lower case alike, accents in one form.
    public static func key(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.lowercased()
    }

    /// A checkout can write Windows line endings where the repository keeps Unix ones: such a file
    /// isn't an edit.
    private static func withUnixLineEndings(_ content: Data) -> Data {
        var result: [UInt8] = []
        result.reserveCapacity(content.count)
        content.withUnsafeBytes { bytes in
            for byte in bytes {
                if byte == UInt8(ascii: "\n"), result.last == UInt8(ascii: "\r") { result.removeLast() }
                result.append(byte)
            }
        }
        return Data(result)
    }
}
