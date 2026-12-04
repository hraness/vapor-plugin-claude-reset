import ClaudeResetCore
import Foundation
import XCTest

final class StoreIdTests: XCTestCase {
    func testRFC4122UUIDv5TestVector() {
        // Standard DNS namespace UUID from RFC 4122 Appendix C.
        let dnsNamespace = UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8")!
        let derived = StoreId.uuidV5(namespace: dnsNamespace, name: "python.org")
        XCTAssertEqual(derived.uuidString.lowercased(), "886313e1-3b8a-5372-9b90-0c9aee199e5d")
    }

    func testDeterministicPerAccount() {
        let first = StoreId.uuid(for: "claude-personal")
        let second = StoreId.uuid(for: "claude-personal")
        let trimmed = StoreId.uuid(for: "  claude-personal \n")
        let other = StoreId.uuid(for: "claude-work")

        XCTAssertEqual(first, second)
        XCTAssertEqual(first, trimmed)
        XCTAssertNotEqual(first, other)

        // Verify version nibble == 5 and variant == RFC 4122 (10xxxxxx).
        XCTAssertEqual(first.uuid.6 & 0xF0, 0x50)
        XCTAssertEqual(first.uuid.8 & 0xC0, 0x80)
    }
}
