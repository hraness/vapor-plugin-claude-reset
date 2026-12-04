import Foundation

/// Shared constants for the Claude weekly reset claimer plugin.
public enum ClaimResetConstants {
    public static let defaultClaimURL = "https://claude.ai/settings/usage"
    public static let pluginVersion = "0.1.1"
    public static let supportedAction = "claim_reset"
    public static let supportedProvider = "claude"
}

/// Outcome status matching `vapor_proto::ClaimResetStatus`.
public enum ClaimResetStatus: String, Codable, Equatable, Sendable {
    case restored
    case submitted
    case notClaimed = "not_claimed"
    case notOffered = "not_offered"
    case unavailable
}

/// Usage reading for a single rolling quota window, matching `vapor_proto::QuotaWindow`.
public struct QuotaWindow: Codable, Equatable, Sendable {
    public let used: UInt16
    public let resetsAtSecs: UInt64?
    public let windowSecs: UInt64

    enum CodingKeys: String, CodingKey {
        case used
        case resetsAtSecs = "resets_at_secs"
        case windowSecs = "window_secs"
    }

    public init(used: UInt16, resetsAtSecs: UInt64? = nil, windowSecs: UInt64) {
        self.used = used
        self.resetsAtSecs = resetsAtSecs
        self.windowSecs = windowSecs
    }
}

/// Named quota pool, matching `vapor_proto::QuotaGroup`.
public struct QuotaGroup: Codable, Equatable, Sendable {
    public let name: String
    public let models: [String]
    public let fiveHour: QuotaWindow?
    public let weekly: QuotaWindow?

    enum CodingKeys: String, CodingKey {
        case name
        case models
        case fiveHour = "five_hour"
        case weekly
    }

    public init(
        name: String,
        models: [String],
        fiveHour: QuotaWindow? = nil,
        weekly: QuotaWindow? = nil
    ) {
        self.name = name
        self.models = models
        self.fiveHour = fiveHour
        self.weekly = weekly
    }
}

/// Point-in-time usage observation, matching `vapor_proto::UsageSnapshot`.
public struct UsageSnapshot: Codable, Equatable, Sendable {
    public let observedAtSecs: UInt64
    public let fiveHour: QuotaWindow?
    public let weekly: QuotaWindow?
    public let groups: [QuotaGroup]?
    public let earnedResetAvailable: Bool?

    enum CodingKeys: String, CodingKey {
        case observedAtSecs = "observed_at_secs"
        case fiveHour = "five_hour"
        case weekly
        case groups
        case earnedResetAvailable = "earned_reset_available"
    }

    public init(
        observedAtSecs: UInt64,
        fiveHour: QuotaWindow? = nil,
        weekly: QuotaWindow? = nil,
        groups: [QuotaGroup]? = nil,
        earnedResetAvailable: Bool? = nil
    ) {
        self.observedAtSecs = observedAtSecs
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.groups = groups
        self.earnedResetAvailable = earnedResetAvailable
    }
}

/// Account payload within `PluginActionRequest`, compatible with both full
/// `vapor_proto::AccountRecord` and minimal account payloads.
public struct PluginAccount: Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let provider: String
    public let pinnedHost: String?
    public let configDir: String?
    public let usage: UsageSnapshot?
    public let activeSessions: UInt32?
    public let activeFrontierSessions: UInt32?
    public let supportsImages: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case provider
        case pinnedHost = "pinned_host"
        case configDir = "config_dir"
        case usage
        case activeSessions = "active_sessions"
        case activeFrontierSessions = "active_frontier_sessions"
        case supportsImages = "supports_images"
    }

    public init(
        id: String,
        label: String,
        provider: String = ClaimResetConstants.supportedProvider,
        pinnedHost: String? = nil,
        configDir: String? = nil,
        usage: UsageSnapshot? = nil,
        activeSessions: UInt32? = nil,
        activeFrontierSessions: UInt32? = nil,
        supportsImages: Bool? = nil
    ) {
        self.id = id
        self.label = label
        self.provider = provider
        self.pinnedHost = pinnedHost
        self.configDir = configDir
        self.usage = usage
        self.activeSessions = activeSessions
        self.activeFrontierSessions = activeFrontierSessions
        self.supportsImages = supportsImages
    }

    /// Best-effort expected email address inferred from `label` or `id` when formatted as an email.
    public var expectedEmail: String? {
        for candidate in [label, id] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.looksLikeEmail(trimmed) {
                return trimmed.lowercased()
            }
        }
        return nil
    }

    public static func looksLikeEmail(_ value: String) -> Bool {
        guard !value.isEmpty,
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else {
            return false
        }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[0].isEmpty,
              parts[1].contains("."),
              !parts[1].hasPrefix("."),
              !parts[1].hasSuffix(".")
        else {
            return false
        }
        return true
    }
}

/// Stdin JSON payload sent by `vapord` to a capability plugin (`vapor_proto::PluginActionRequest`).
public struct PluginActionRequest: Codable, Equatable, Sendable {
    public let action: String
    public let idempotencyKey: String
    public let account: PluginAccount
    public let claimURL: String?

    enum CodingKeys: String, CodingKey {
        case action
        case idempotencyKey = "idempotency_key"
        case account
        case claimURL = "claim_url"
    }

    public init(
        action: String = ClaimResetConstants.supportedAction,
        idempotencyKey: String,
        account: PluginAccount,
        claimURL: String? = nil
    ) {
        self.action = action
        self.idempotencyKey = idempotencyKey
        self.account = account
        self.claimURL = claimURL
    }

    /// Returns a validated HTTPS claude.ai claim URL, falling back to `defaultClaimURL`.
    public var resolvedClaimURL: String {
        guard let raw = claimURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              parsed.scheme?.lowercased() == "https",
              let host = parsed.host?.lowercased(),
              host == "claude.ai" || host.hasSuffix(".claude.ai")
        else {
            return ClaimResetConstants.defaultClaimURL
        }
        return parsed.absoluteString
    }

    public static func decode(from data: Data) throws -> PluginActionRequest {
        try JSONDecoder().decode(PluginActionRequest.self, from: data)
    }

    public static func decode(from jsonString: String) throws -> PluginActionRequest {
        guard let data = jsonString.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "Input is not valid UTF-8")
            )
        }
        return try decode(from: data)
    }
}

/// Stdout JSON payload returned by a capability plugin (`vapor_proto::PluginActionResponse`).
public struct PluginActionResponse: Codable, Equatable, Sendable {
    public let status: ClaimResetStatus
    public let reason: String?
    public let claimURL: String?

    enum CodingKeys: String, CodingKey {
        case status
        case reason
        case claimURL = "claim_url"
    }

    public init(
        status: ClaimResetStatus,
        reason: String? = nil,
        claimURL: String? = ClaimResetConstants.defaultClaimURL
    ) {
        self.status = status
        self.reason = reason
        self.claimURL = claimURL
    }

    public static func submitted(
        reason: String,
        claimURL: String = ClaimResetConstants.defaultClaimURL
    ) -> PluginActionResponse {
        PluginActionResponse(status: .submitted, reason: reason, claimURL: claimURL)
    }

    public static func notClaimed(
        reason: String,
        claimURL: String = ClaimResetConstants.defaultClaimURL
    ) -> PluginActionResponse {
        PluginActionResponse(status: .notClaimed, reason: reason, claimURL: claimURL)
    }

    public static func notOffered(
        reason: String,
        claimURL: String = ClaimResetConstants.defaultClaimURL
    ) -> PluginActionResponse {
        PluginActionResponse(status: .notOffered, reason: reason, claimURL: claimURL)
    }

    public static func unavailable(
        reason: String,
        claimURL: String = ClaimResetConstants.defaultClaimURL
    ) -> PluginActionResponse {
        PluginActionResponse(status: .unavailable, reason: reason, claimURL: claimURL)
    }

    public func encodeJSONLine() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard let line = String(data: data, encoding: .utf8) else {
            throw EncodingError.invalidValue(
                self,
                .init(codingPath: [], debugDescription: "Failed to encode response as UTF-8")
            )
        }
        return line
    }
}
