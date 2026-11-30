import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Darwin)
import Darwin
#endif

public enum UpdateInstallMode: String, Codable, Sendable {
    case ask
}

public enum UpdateFailureResponse: Equatable, Sendable {
    /// A failed check must not skip the version. Skip is only a person's choice.
    case dismiss
}

public enum UpdateRejection: Error, Equatable, Sendable {
    case notHTTPS
    case notNewer
    case checksumMismatch
    case signatureMismatch
    case rateLimited
    case unavailable
}

public struct UpdateOffer: Equatable, Sendable {
    public var version: String
    public var notes: String
    public var downloadURL: URL

    public init(version: String, notes: String, downloadURL: URL) {
        self.version = version
        self.notes = notes
        self.downloadURL = downloadURL
    }
}

public enum UpdatePolicy {
    /// Installs always ask. There is no automatic install.
    public static let defaultInstallMode = UpdateInstallMode.ask
    public static let failureResponse = UpdateFailureResponse.dismiss

    public static func compare(current: String, remote: String) -> ComparisonResult {
        let left = components(current)
        let right = components(remote)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a < b { return .orderedAscending }
            if a > b { return .orderedDescending }
        }
        return .orderedSame
    }

    /// Version and HTTPS only. The file's hash and signature are checked after Sparkle writes it.
    public static func consider(
        currentVersion: String,
        remoteVersion: String,
        downloadURL: URL,
        notes: String
    ) -> Result<UpdateOffer, UpdateRejection> {
        guard let scheme = downloadURL.scheme?.lowercased(), scheme == "https" else {
            return .failure(.notHTTPS)
        }
        guard compare(current: currentVersion, remote: remoteVersion) == .orderedAscending else {
            return .failure(.notNewer)
        }
        return .success(
            UpdateOffer(version: remoteVersion, notes: summaryLines(from: notes), downloadURL: downloadURL)
        )
    }

    public static func decide(
        currentVersion: String,
        remoteVersion: String,
        downloadURL: URL,
        notes: String,
        checksumMatches: Bool,
        designatedRequirementMatches: Bool
    ) -> Result<UpdateOffer, UpdateRejection> {
        guard let scheme = downloadURL.scheme?.lowercased(), scheme == "https" else {
            return .failure(.notHTTPS)
        }
        guard compare(current: currentVersion, remote: remoteVersion) == .orderedAscending else {
            return .failure(.notNewer)
        }
        guard checksumMatches else { return .failure(.checksumMismatch) }
        guard designatedRequirementMatches else { return .failure(.signatureMismatch) }
        return .success(
            UpdateOffer(
                version: remoteVersion,
                notes: summaryLines(from: notes),
                downloadURL: downloadURL
            )
        )
    }

    /// Install stays quiet for a second, the same arming as an approval.
    public static func installArmed(visibleSince: Date, now: Date) -> Bool {
        now.timeIntervalSince(visibleSince) >= 1
    }

    /// The card waits until Pebble is idle and nothing is being shared.
    public static func shouldPresentUpdateCard(
        idle: Bool,
        cardsCollapsed: Bool,
        dragging: Bool,
        ringOpen: Bool,
        snoozed: Bool,
        userInitiated: Bool
    ) -> Bool {
        guard idle, !cardsCollapsed, !dragging, !ringOpen else { return false }
        if snoozed && !userInitiated { return false }
        return true
    }

    public static func summaryLines(from notes: String, limit: Int = 3) -> String {
        let lines = notes
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty && !line.lowercased().hasPrefix("sha256")
            }
        return lines.prefix(limit).joined(separator: "\n")
    }

    /// Checks the bytes Sparkle actually wrote and the designated requirement of that app.
    public static func verifyDownloaded(
        expectedSHA256: String,
        actualSHA256: String,
        designatedRequirementMatches: Bool
    ) -> Result<Void, UpdateRejection> {
        let expected = expectedSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let actual = actualSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expected.count == 64, actual == expected else { return .failure(.checksumMismatch) }
        guard designatedRequirementMatches else { return .failure(.signatureMismatch) }
        return .success(())
    }

    /// The archive Sparkle just wrote: the one new file with the enclosure's name.
    /// Anything else, including an older zip sitting in the same folder, is refused.
    public static func exactNewFile(before: Set<String>, after: Set<String>, fileName: String) -> String? {
        let added = after.subtracting(before).filter { URL(fileURLWithPath: $0).lastPathComponent == fileName }
        guard added.count == 1 else { return nil }
        return added.first
    }

    public static func rejectionMessage(_ rejection: UpdateRejection) -> String {
        switch rejection {
        case .notHTTPS: return "Update failed: the download was not HTTPS."
        case .notNewer: return "You're already on this version."
        case .checksumMismatch: return "Update failed: the checksum did not match. Staying on this version."
        case .signatureMismatch: return "Update failed: the signature did not match this PAT. Staying on this version."
        case .rateLimited: return "Update check paused: GitHub asked us to wait."
        case .unavailable: return "Update check failed. Staying on this version."
        }
    }

    private static func components(_ version: String) -> [Int] {
        version.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "v" || $0 == "V" }).compactMap { Int($0) }
    }
}

public enum UpdateInstaller {
    public static func sha256Hex(of data: Data) -> String {
        #if canImport(CryptoKit)
        return CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        return SHA256.hash(data)
        #endif
    }

    public static func checksumMatches(file: URL, expectedHex: String) throws -> Bool {
        let data = try Data(contentsOf: file)
        let actual = sha256Hex(of: data)
        return actual.lowercased() == clean(expectedHex).lowercased()
    }

    public static func replace(appAt destination: URL, with source: URL) throws {
        let parent = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let scratch = parent.appendingPathComponent(".PAT-update-\(UUID().uuidString)")
        if FileManager.default.fileExists(atPath: scratch.path) {
            try FileManager.default.removeItem(at: scratch)
        }
        try FileManager.default.copyItem(at: source, to: scratch)
        clearQuarantine(at: scratch)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: scratch, to: destination)
        clearQuarantine(at: destination)
    }

    public static func clearQuarantine(at url: URL) {
        #if canImport(Darwin)
        removexattr(url.path, "com.apple.quarantine", 0)
        if let children = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let child as URL in children {
                removexattr(child.path, "com.apple.quarantine", 0)
            }
        }
        #endif
    }

    private static func clean(_ hex: String) -> String {
        hex.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? hex
    }
}

#if !canImport(CryptoKit)
/// Linux test fallback. The Mac build uses CryptoKit.
enum SHA256 {
    static func hash(_ data: Data) -> String {
        var input = [UInt8](data)
        let bitCount = UInt64(input.count) * 8
        input.append(0x80)
        while (input.count % 64) != 56 { input.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            input.append(UInt8((bitCount >> shift) & 0xff))
        }
        var state: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
        ]
        let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        ]
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for chunkStart in stride(from: 0, to: input.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = chunkStart + i * 4
                w[i] = (UInt32(input[j]) << 24) | (UInt32(input[j + 1]) << 16) | (UInt32(input[j + 2]) << 8) | UInt32(input[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = state[0], b = state[1], c = state[2], d = state[3]
            var e = state[4], f = state[5], g = state[6], h = state[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = h &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                h = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            state[0] = state[0] &+ a; state[1] = state[1] &+ b; state[2] = state[2] &+ c; state[3] = state[3] &+ d
            state[4] = state[4] &+ e; state[5] = state[5] &+ f; state[6] = state[6] &+ g; state[7] = state[7] &+ h
        }
        return state.map { String(format: "%08x", $0) }.joined()
    }
}
#endif
