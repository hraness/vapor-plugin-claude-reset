import ClaudeResetCore
import Foundation
import XCTest

final class ProtocolTests: XCTestCase {
    func testDecodesFullVaporProtoRequest() throws {
        let json = """
        {
          "action": "claim_reset",
          "idempotency_key": "claude:acct-1:2026-W49",
          "account": {
            "id": "acct-1",
            "label": "alice@example.com",
            "provider": "claude",
            "pinned_host": "hraness1",
            "config_dir": "/Users/bg/.local/state/diocles/claude-profiles/abc/config",
            "readiness": {
              "limited": {
                "resets_at_secs": 1765000000,
                "reason": "weekly limit reached"
              }
            },
            "usage": {
              "observed_at_secs": 1764900000,
              "five_hour": {
                "used": 10000,
                "resets_at_secs": 1764918000,
                "window_secs": 18000
              },
              "weekly": {
                "used": 10000,
                "resets_at_secs": 1765000000,
                "window_secs": 604800
              },
              "groups": [],
              "earned_reset_available": true
            },
            "active_sessions": 0,
            "active_frontier_sessions": 0,
            "supports_images": true
          },
          "claim_url": "https://claude.ai/settings/usage"
        }
        """

        let req = try PluginActionRequest.decode(from: json)
        XCTAssertEqual(req.action, "claim_reset")
        XCTAssertEqual(req.idempotencyKey, "claude:acct-1:2026-W49")
        XCTAssertEqual(req.account.id, "acct-1")
        XCTAssertEqual(req.account.label, "alice@example.com")
        XCTAssertEqual(req.account.provider, "claude")
        XCTAssertEqual(req.account.configDir, "/Users/bg/.local/state/diocles/claude-profiles/abc/config")
        XCTAssertEqual(req.account.usage?.earnedResetAvailable, true)
        XCTAssertEqual(req.account.usage?.weekly?.used, 10000)
        XCTAssertEqual(req.account.expectedEmail, "alice@example.com")
        XCTAssertEqual(req.resolvedClaimURL, "https://claude.ai/settings/usage")
    }

    func testDecodesMinimalRequest() throws {
        let json = """
        {
          "action": "claim_reset",
          "idempotency_key": "k-1",
          "account": {
            "id": "work-claude",
            "label": "Work Claude",
            "provider": "claude"
          }
        }
        """

        let req = try PluginActionRequest.decode(from: json)
        XCTAssertEqual(req.account.id, "work-claude")
        XCTAssertNil(req.account.expectedEmail)
        XCTAssertNil(req.claimURL)
        XCTAssertEqual(req.resolvedClaimURL, ClaimResetConstants.defaultClaimURL)
    }

    func testResponseRoundTripWithVaporProtoStatuses() throws {
        let cases: [(PluginActionResponse, String)] = [
            (.submitted(reason: "Clicked reset"), "submitted"),
            (.notClaimed(reason: "Needs sign-in"), "not_claimed"),
            (.notOffered(reason: "No offer"), "not_offered"),
            (.unavailable(reason: "Bad input"), "unavailable"),
        ]

        for (response, expectedStatus) in cases {
            let line = try response.encodeJSONLine()
            XCTAssertFalse(line.contains("\n"))
            XCTAssertTrue(line.contains("\"status\":\"\(expectedStatus)\""))
            XCTAssertTrue(line.contains("\"claim_url\":\"https://claude.ai/settings/usage\""))

            let decoded = try JSONDecoder().decode(
                PluginActionResponse.self,
                from: Data(line.utf8)
            )
            XCTAssertEqual(decoded, response)
        }
    }

    func testResolvedClaimURLSafety() {
        let account = PluginAccount(id: "a1", label: "a1")

        let foreign = PluginActionRequest(
            idempotencyKey: "k1",
            account: account,
            claimURL: "https://evil.example.com/settings/usage"
        )
        XCTAssertEqual(foreign.resolvedClaimURL, ClaimResetConstants.defaultClaimURL)

        let insecure = PluginActionRequest(
            idempotencyKey: "k2",
            account: account,
            claimURL: "http://claude.ai/settings/usage"
        )
        XCTAssertEqual(insecure.resolvedClaimURL, ClaimResetConstants.defaultClaimURL)

        let validSubpath = PluginActionRequest(
            idempotencyKey: "k3",
            account: account,
            claimURL: "https://claude.ai/settings/usage?tab=weekly"
        )
        XCTAssertEqual(validSubpath.resolvedClaimURL, "https://claude.ai/settings/usage?tab=weekly")
    }
}
