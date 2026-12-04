import Darwin
import Foundation

/// A single recorded weekly reset submission in the idempotency journal.
public struct JournalEntry: Codable, Equatable, Sendable {
    public let idempotencyKey: String
    public let accountId: String
    public let recordedAtSecs: UInt64
    public let claimURL: String
    public let status: String

    enum CodingKeys: String, CodingKey {
        case idempotencyKey = "idempotency_key"
        case accountId = "account_id"
        case recordedAtSecs = "recorded_at_secs"
        case claimURL = "claim_url"
        case status
    }

    public init(
        idempotencyKey: String,
        accountId: String,
        recordedAtSecs: UInt64 = UInt64(Date().timeIntervalSince1970),
        claimURL: String = ClaimResetConstants.defaultClaimURL,
        status: String = ClaimResetStatus.submitted.rawValue
    ) {
        self.idempotencyKey = idempotencyKey
        self.accountId = accountId
        self.recordedAtSecs = recordedAtSecs
        self.claimURL = claimURL
        self.status = status
    }
}

/// On-disk JSON structure for the weekly idempotency journal.
public struct JournalDocument: Codable, Equatable, Sendable {
    public let version: Int
    public var entries: [String: JournalEntry]

    public init(version: Int = 1, entries: [String: JournalEntry] = [:]) {
        self.version = version
        self.entries = entries
    }
}

public enum ResetJournalError: Error, Equatable, CustomStringConvertible {
    case emptyIdempotencyKey
    case lockFailed(Int32)
    case atomicRenameFailed(Int32)

    public var description: String {
        switch self {
        case .emptyIdempotencyKey:
            return "Idempotency key must not be empty"
        case .lockFailed(let code):
            return "Failed to lock journal file (errno \(code))"
        case .atomicRenameFailed(let code):
            return "Failed to atomically replace journal file (errno \(code))"
        }
    }
}

/// Atomic, file-locked weekly idempotency journal stored at
/// `~/.local/state/vapor/claude-reset-journal.json` by default.
///
/// Entries are persisted *before* clicking "Reset for free" so a weekly window
/// is never double-clicked even across crashes or retries.
public final class ResetJournal: Sendable {
    public let fileURL: URL

    public static var defaultURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent(".local", isDirectory: true)
            .appendingPathComponent("state", isDirectory: true)
            .appendingPathComponent("vapor", isDirectory: true)
            .appendingPathComponent("claude-reset-journal.json", isDirectory: false)
    }

    public init(fileURL: URL = ResetJournal.defaultURL) {
        self.fileURL = fileURL
    }

    /// Loads the current journal document, returning an empty document if the file does not exist.
    public func load() throws -> JournalDocument {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return JournalDocument()
        }
        let data = try Data(contentsOf: fileURL)
        if data.isEmpty {
            return JournalDocument()
        }
        return try JSONDecoder().decode(JournalDocument.self, from: data)
    }

    /// Returns whether `idempotencyKey` has already been recorded.
    public func contains(idempotencyKey: String) throws -> Bool {
        try entry(for: idempotencyKey) != nil
    }

    /// Returns the existing journal entry for `idempotencyKey`, if present.
    public func entry(for idempotencyKey: String) throws -> JournalEntry? {
        let doc = try load()
        return doc.entries[idempotencyKey]
    }

    /// Atomically records `entry` if `entry.idempotencyKey` is not already present.
    ///
    /// - Returns: `true` if the entry was newly written, `false` if it already existed.
    public func recordIfAbsent(_ entry: JournalEntry) throws -> Bool {
        let trimmedKey = entry.idempotencyKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw ResetJournalError.emptyIdempotencyKey
        }

        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        return try withExclusiveLock(in: directory) {
            var doc = try load()
            if doc.entries[entry.idempotencyKey] != nil {
                return false
            }
            doc.entries[entry.idempotencyKey] = entry
            try writeAtomically(doc, in: directory)
            return true
        }
    }

    private func withExclusiveLock<T>(in directory: URL, _ body: () throws -> T) throws -> T {
        let lockURL = directory.appendingPathComponent(fileURL.lastPathComponent + ".lock")
        let fd = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw ResetJournalError.lockFailed(errno)
        }
        defer {
            _ = flock(fd, LOCK_UN)
            close(fd)
        }
        guard flock(fd, LOCK_EX) == 0 else {
            throw ResetJournalError.lockFailed(errno)
        }
        return try body()
    }

    private func writeAtomically(_ doc: JournalDocument, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(doc)
        data.append(0x0A)

        let tempURL = directory.appendingPathComponent(
            ".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)"
        )
        try data.write(to: tempURL, options: [])

        // Flush temp file to disk before atomic rename.
        let fd = open(tempURL.path, O_RDONLY)
        if fd >= 0 {
            _ = fsync(fd)
            close(fd)
        }

        if rename(tempURL.path, fileURL.path) != 0 {
            let err = errno
            try? FileManager.default.removeItem(at: tempURL)
            throw ResetJournalError.atomicRenameFailed(err)
        }
    }
}
