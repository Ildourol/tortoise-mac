import Foundation

/// Mandatory whole-file SHA-256 build signature gate for executable patches (`ADR-004`, `P2-03`).
/// Never trusts `"1.18.1"` / `"7272"` strings alone.
public struct KnownClientProfile: Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let expectedFileSize: Int64
    public let expectedSHA256: String
    public let versionLabel: String
    public let buildNumber: String
    /// Remains `false` until validated on Apple Silicon macOS with a disposable client copy.
    public let binaryPatchesAllowed: Bool
    public let notes: String

    public init(
        id: String,
        displayName: String,
        expectedFileSize: Int64,
        expectedSHA256: String,
        versionLabel: String,
        buildNumber: String,
        binaryPatchesAllowed: Bool = false,
        notes: String
    ) {
        self.id = id
        self.displayName = displayName
        self.expectedFileSize = expectedFileSize
        self.expectedSHA256 = expectedSHA256.lowercased()
        self.versionLabel = versionLabel
        self.buildNumber = buildNumber
        self.binaryPatchesAllowed = binaryPatchesAllowed
        self.notes = notes
    }
}

public enum ExeSignatureGate {
    /// Identifies the supplied modified client without granting it patch permissions.
    public static let tweaked7272 = KnownClientProfile(
        id: "turtle-1.18.1-7272-tweaked",
        displayName: "Turtle WoW 1.18.1 (build 7272, Tweaked)",
        expectedFileSize: 4_907_008,
        expectedSHA256: "23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577",
        versionLabel: "1.18.1",
        buildNumber: "7272",
        binaryPatchesAllowed: false,
        notes: "User-modified client. Exact file identity only. Preserve existing tweaks."
    )

    /// Known client profiles. All have `binaryPatchesAllowed == false` by default
    /// until verified on physical Apple Silicon hardware (MacBook Air M4).
    public static let knownProfiles: [KnownClientProfile] = [
        tweaked7272,
        KnownClientProfile(
            id: "turtle-1.18.1-7272-hotfix-2026-04-12",
            displayName: "Turtle WoW 1.18.1 (build 7272, Hotfix 2026-04-12)",
            expectedFileSize: 4_907_008,
            expectedSHA256: "6c511221c8e6a685cb2bb660ee0d5dc2b7a24ccd75f27ce03d8b81e4d4b6ee0d",
            versionLabel: "1.18.1",
            buildNumber: "7272",
            binaryPatchesAllowed: false,
            notes: "Inspected read-only. farClip=777, fieldOfView=90 deg, soundInBackground=false (differ from OctoWoW). All binary patches stay OFF until MacBook Air M4 testing."
        ),
    ]

    public enum Decision: Sendable, Equatable {
        case matchedProfile(KnownClientProfile)
        case unknownBinary(sha256: String, size: Int64)
    }

    public static func evaluate(
        sha256: String,
        fileSize: Int64,
        profiles: [KnownClientProfile] = knownProfiles
    ) -> Decision {
        let lower = sha256.lowercased()
        if let profile = profiles.first(where: { $0.expectedSHA256 == lower && $0.expectedFileSize == fileSize }) {
            return .matchedProfile(profile)
        }
        return .unknownBinary(sha256: lower, size: fileSize)
    }

    /// Returns `true` ONLY when the exact whole-file SHA-256 and size match an allowlisted profile
    /// whose `binaryPatchesAllowed` flag is explicitly `true`.
    public static func allowsBinaryPatching(
        sha256: String,
        fileSize: Int64,
        profiles: [KnownClientProfile] = knownProfiles
    ) -> Bool {
        guard case .matchedProfile(let profile) = evaluate(sha256: sha256, fileSize: fileSize, profiles: profiles) else {
            return false
        }
        return profile.binaryPatchesAllowed
    }
}
