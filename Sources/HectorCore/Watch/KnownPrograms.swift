import CryptoKit
import Foundation

/// What a persistence item ran the last time it was seen, to tell when a known item starts
/// something else: its identity (file and label) stays the same then, so it is not "new".
public struct ProgramFingerprint: Codable, Equatable, Sendable {
    public var program: String
    /// SHA-256 of the arguments, the account and injected libraries: arguments may hold
    /// passwords, which have no place in another file.
    public var launch: String
    /// Who signed the program, `nil` when that could not be read.
    public var signer: String?

    /// `nil` for the items that are not followed: a cron job or an SSH key has its text in its
    /// identity, and shell files and browser extensions change all the time.
    public init?(_ item: PersistenceItem, signature: CodeSignatureInfo?) {
        guard [.launchAgent, .launchDaemon, .loginItem, .backgroundTask].contains(item.category),
              let program = item.executablePath else { return nil }
        self.program = program
        let facts = [item.details["userName"] ?? "", item.details["injects"] ?? ""] + item.arguments
        let data = (try? JSONEncoder().encode(facts)) ?? Data()
        launch = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        signer = signature.map(Self.signer)
    }

    /// Coarse on purpose: an update by the same developer, or a notarization ticket this Mac did
    /// not know yet, is not a change.
    static func signer(_ signature: CodeSignatureInfo) -> String {
        switch signature.trustLevel {
        case .apple: "Apple"
        case .appStore, .developerIDNotarized, .developerID, .otherCertificate:
            signature.teamIdentifier.map { "team \($0)" } ?? signature.signerName ?? "an unnamed certificate"
        case .adHoc: "nobody (ad hoc)"
        case .unsigned: "nobody (unsigned)"
        case .invalid: "nobody (invalid signature)"
        }
    }

    /// What differs from `old`, in plain words; empty when nothing does.
    func changes(from old: ProgramFingerprint) -> [String] {
        var changes: [String] = []
        if program != old.program { changes.append("runs \(program) instead of \(old.program)") }
        if launch != old.launch { changes.append("is started with other arguments or settings") }
        if let signer, let before = old.signer, signer != before { changes.append("is signed by \(signer) instead of \(before)") }
        return changes
    }
}

/// The fingerprint of every item seen, by item identifier.
public struct KnownPrograms: Codable, Equatable, Sendable {
    public private(set) var programs: [String: ProgramFingerprint] = [:]

    public init() {}

    /// Records `current` and returns what changed, in words, by item. An item seen for the first
    /// time is recorded without being reported; one that is gone stays known, so that it cannot
    /// come back running something else unnoticed.
    public mutating func admit(_ current: [String: ProgramFingerprint]) -> [String: [String]] {
        var changed: [String: [String]] = [:]
        for (id, fingerprint) in current {
            // Two entries with one identity are told apart by their order only ("#2"), which
            // can change from scan to scan.
            if id.contains(/#\d+$/) || current[id + "#2"] != nil { continue }
            var fingerprint = fingerprint
            if let old = programs[id] {
                let changes = fingerprint.changes(from: old)
                if !changes.isEmpty { changed[id] = changes }
                if fingerprint.signer == nil { fingerprint.signer = old.signer }
            }
            programs[id] = fingerprint
        }
        // A stream of new items cannot grow the file without bound.
        if programs.count > KnownSet.maximumKeysPerGroup { programs = programs.filter { current[$0.key] != nil } }
        return changed
    }

    /// A missing or damaged file starts empty.
    public static func load(from url: URL = defaultURL) -> KnownPrograms {
        guard let data = try? Data(contentsOf: url), data.count < 16 << 20,
              let known = try? JSONDecoder().decode(KnownPrograms.self, from: data) else { return KnownPrograms() }
        return known
    }

    public func save(to url: URL = defaultURL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static var defaultURL: URL { LegacyMigration.userDataDirectory.appending(path: "known-programs.json") }
}
