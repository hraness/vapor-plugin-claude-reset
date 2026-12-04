import CryptoKit
import Foundation

/// Deterministic UUIDv5 (RFC 4122 §4.3) mapping from a Vapor `account_id`
/// to a stable `UUID` for `WKWebsiteDataStore(forIdentifier:)`.
///
/// Each Claude account receives its own isolated, persistent WebKit cookie
/// and storage container without ever touching Chrome profiles.
public enum StoreId {
    /// Fixed namespace UUID dedicated to `vapor-plugin-claude-reset`.
    public static let namespace = UUID(uuidString: "7B6E3A40-9C2D-4F18-B5A1-3E8D7C6B5A49")!

    /// Returns a deterministic UUIDv5 for the given `accountId`.
    public static func uuid(for accountId: String) -> UUID {
        let normalized = accountId.trimmingCharacters(in: .whitespacesAndNewlines)
        return uuidV5(namespace: namespace, name: normalized)
    }

    /// Computes an RFC 4122 Section 4.3 UUIDv5 (SHA-1) from a namespace UUID and UTF-8 name.
    public static func uuidV5(namespace: UUID, name: String) -> UUID {
        var hasher = Insecure.SHA1()
        withUnsafeBytes(of: namespace.uuid) { rawBuffer in
            hasher.update(bufferPointer: rawBuffer)
        }
        if let nameData = name.data(using: .utf8) {
            hasher.update(data: nameData)
        }

        let digest = Array(hasher.finalize())
        var bytes: uuid_t = (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        )

        // Set version to 5 (0101xxxx).
        bytes.6 = (bytes.6 & 0x0F) | 0x50
        // Set variant to RFC 4122 (10xxxxxx).
        bytes.8 = (bytes.8 & 0x3F) | 0x80

        return UUID(uuid: bytes)
    }
}
