import ClaudeResetCore
import Foundation
import XCTest

final class JournalTests: XCTestCase {
    private func makeTempJournalURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vapor-claude-reset-tests-\(UUID().uuidString)", isDirectory: true)
        return dir.appendingPathComponent("claude-reset-journal.json", isDirectory: false)
    }

    func testMissingJournalLoadsEmpty() throws {
        let url = makeTempJournalURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let journal = ResetJournal(fileURL: url)
        XCTAssertEqual(try journal.load(), JournalDocument())
        XCTAssertFalse(try journal.contains(idempotencyKey: "week-1"))
    }

    func testRecordOncePreventsDuplicate() throws {
        let url = makeTempJournalURL()
        let dir = url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }

        let journal = ResetJournal(fileURL: url)
        let entry = JournalEntry(
            idempotencyKey: "claude:acct-1:2026-W49",
            accountId: "acct-1",
            recordedAtSecs: 1764900000
        )

        XCTAssertTrue(try journal.recordIfAbsent(entry))
        XCTAssertFalse(try journal.recordIfAbsent(entry))

        // Reload via a fresh instance to verify atomic on-disk persistence.
        let reloaded = ResetJournal(fileURL: url)
        XCTAssertTrue(try reloaded.contains(idempotencyKey: "claude:acct-1:2026-W49"))
        XCTAssertEqual(try reloaded.entry(for: "claude:acct-1:2026-W49"), entry)

        // Verify no leftover temp files remain in the directory.
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.filter { $0.contains(".tmp.") }.isEmpty)
    }

    func testMultipleKeysAndEmptyRejection() throws {
        let url = makeTempJournalURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let journal = ResetJournal(fileURL: url)
        let k1 = JournalEntry(idempotencyKey: "acct-1:2026-W49", accountId: "acct-1", recordedAtSecs: 100)
        let k2 = JournalEntry(idempotencyKey: "acct-1:2026-W50", accountId: "acct-1", recordedAtSecs: 200)

        XCTAssertTrue(try journal.recordIfAbsent(k1))
        XCTAssertTrue(try journal.recordIfAbsent(k2))

        let doc = try journal.load()
        XCTAssertEqual(doc.entries.count, 2)
        XCTAssertEqual(doc.entries[k1.idempotencyKey], k1)
        XCTAssertEqual(doc.entries[k2.idempotencyKey], k2)

        let emptyEntry = JournalEntry(idempotencyKey: "   ", accountId: "acct-1")
        XCTAssertThrowsError(try journal.recordIfAbsent(emptyEntry)) { error in
            XCTAssertEqual(error as? ResetJournalError, .emptyIdempotencyKey)
        }
    }
}
