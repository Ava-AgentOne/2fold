import Foundation

/// The small file each release carries on 2fold's GitHub page (`latest.json`), which 2fold reads
/// to see whether there is a newer version. `Scripts/release-tool.swift` writes it.
///
///     { "version": "1.1", "date": "2026-12-20", "minimumSystemVersion": "14.0",
///       "notes": ["What changed, in one line each"],
///       "mac": { "url": "https://github.com/Ava-AgentOne/2fold/releases/download/v1.1/2fold-1.1.zip",
///                "sha256": "…", "size": 1234567, "signature": "…" } }
struct UpdateFeed: Decodable, Equatable {
    let version: String
    let date: String?
    let minimumSystemVersion: String?
    let notes: [String]
    let mac: UpdateFile

    private enum CodingKeys: String, CodingKey {
        case version, date, minimumSystemVersion, notes, mac
    }

    init(version: String, date: String?, minimumSystemVersion: String?, notes: [String], mac: UpdateFile) {
        self.version = version
        self.date = date
        self.minimumSystemVersion = minimumSystemVersion
        self.notes = notes
        self.mac = mac
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(String.self, forKey: .version)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        minimumSystemVersion = try container.decodeIfPresent(String.self, forKey: .minimumSystemVersion)
        notes = try container.decodeIfPresent([String].self, forKey: .notes) ?? []
        mac = try container.decode(UpdateFile.self, forKey: .mac)
    }
}

/// The new 2fold.app, zipped: where it is, its size, its SHA-256, and the release key's
/// signature over the zip (Ed25519, base64).
struct UpdateFile: Decodable, Equatable {
    let url: String
    let sha256: String
    let size: Int64?
    let signature: String
}

enum VersionNumber {
    /// -1, 0 or 1: how version `a` compares with `b`, number by number ("1.10" is newer
    /// than "1.9"; "1.1" equals "1.1.0").
    static func compare(_ a: String, _ b: String) -> Int {
        let left = a.split(separator: ".").map { Int($0) ?? 0 }
        let right = b.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let x = index < left.count ? left[index] : 0
            let y = index < right.count ? right[index] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    /// Whether this Mac's macOS is at least `version` ("14.0").
    static func systemIsAtLeast(_ version: String) -> Bool {
        let parts = version.split(separator: ".").map { Int($0) ?? 0 }
        let needed = OperatingSystemVersion(majorVersion: parts.first ?? 0,
                                            minorVersion: parts.count > 1 ? parts[1] : 0,
                                            patchVersion: parts.count > 2 ? parts[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(needed)
    }
}
