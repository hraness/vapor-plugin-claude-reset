import ClaudeResetCore
import Foundation

private func printHelp() {
    let usage = """
    vapor-plugin-claude-reset \(ClaimResetConstants.pluginVersion)
    macOS native WKWebView Claude weekly reset claimer plugin for Vapor.

    USAGE:
      vapor-plugin-claude-reset                     Read one PluginActionRequest JSON line from stdin and emit PluginActionResponse JSON to stdout
      vapor-plugin-claude-reset claim               Same as default mode
      vapor-plugin-claude-reset login <account-id>  Open an interactive WKWebView window to sign in for <account-id>
      vapor-plugin-claude-reset --version           Print version information
      vapor-plugin-claude-reset --help              Print this help message

    ISOLATION:
      Each account uses a deterministic UUIDv5 WKWebsiteDataStore(forIdentifier:)
      so cookies and storage are isolated per account and never touch Chrome.
      Weekly idempotency entries are recorded atomically in:
        \(ResetJournal.defaultURL.path)
    """
    print(usage)
}

private func emitResponse(_ response: PluginActionResponse) {
    do {
        let line = try response.encodeJSONLine()
        print(line)
        fflush(stdout)
    } catch {
        let fallback = #"{"claim_url":"https://claude.ai/settings/usage","reason":"Failed to encode response","status":"unavailable"}"#
        print(fallback)
        fflush(stdout)
    }
}

private func readStdinPayload() -> Data? {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard !data.isEmpty else { return nil }
    guard let text = String(data: data, encoding: .utf8) else { return data }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    // Support either a single JSON line or multi-line JSON; if multiple lines, take the first non-empty JSON line.
    if trimmed.first == "{", trimmed.last == "}", !trimmed.contains("\n") {
        return trimmed.data(using: .utf8)
    }
    if let firstLine = trimmed.split(separator: "\n", omittingEmptySubsequences: true).first,
       let lineData = String(firstLine).data(using: .utf8),
       (try? JSONSerialization.jsonObject(with: lineData)) != nil
    {
        return lineData
    }
    return trimmed.data(using: .utf8)
}

@MainActor
private func runClaimMode() {
    guard let payload = readStdinPayload() else {
        emitResponse(.unavailable(reason: "Empty stdin; expected PluginActionRequest JSON"))
        return
    }

    let request: PluginActionRequest
    do {
        request = try PluginActionRequest.decode(from: payload)
    } catch {
        emitResponse(.unavailable(reason: "Invalid PluginActionRequest JSON: \(error.localizedDescription)"))
        return
    }

    let claimURL = request.resolvedClaimURL

    guard request.action == ClaimResetConstants.supportedAction else {
        emitResponse(.unavailable(reason: "Unsupported action: \(request.action)", claimURL: claimURL))
        return
    }

    guard request.account.provider.lowercased() == ClaimResetConstants.supportedProvider else {
        emitResponse(
            .unavailable(
                reason: "Unsupported provider: \(request.account.provider)",
                claimURL: claimURL
            )
        )
        return
    }

    guard !request.account.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        emitResponse(.unavailable(reason: "Account id must not be empty", claimURL: claimURL))
        return
    }

    guard !request.idempotencyKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        emitResponse(.unavailable(reason: "idempotency_key must not be empty", claimURL: claimURL))
        return
    }

    let journal = ResetJournal()
    do {
        if try journal.contains(idempotencyKey: request.idempotencyKey) {
            emitResponse(
                .notClaimed(
                    reason: "Reset already submitted for idempotency key \(request.idempotencyKey)",
                    claimURL: claimURL
                )
            )
            return
        }
    } catch {
        emitResponse(
            .unavailable(
                reason: "Failed to read idempotency journal: \(error.localizedDescription)",
                claimURL: claimURL
            )
        )
        return
    }

    let claimer = HeadlessClaimer(request: request, journal: journal)
    let response = claimer.run()
    emitResponse(response)
}

let args = Array(CommandLine.arguments.dropFirst())

switch args.first {
case "-h", "--help":
    printHelp()
    exit(0)

case "-v", "--version":
    print("vapor-plugin-claude-reset \(ClaimResetConstants.pluginVersion)")
    exit(0)

case "login":
    guard args.count >= 2 else {
        fputs("error: missing <account-id>\nusage: vapor-plugin-claude-reset login <account-id>\n", stderr)
        exit(2)
    }
    let accountId = args[1].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !accountId.isEmpty else {
        fputs("error: <account-id> must not be empty\n", stderr)
        exit(2)
    }
    let url = URL(string: ClaimResetConstants.defaultClaimURL)!
    MainActor.assumeIsolated {
        let controller = LoginWindowController(accountId: accountId, targetURL: url)
        controller.run()
    }

case nil, "claim":
    MainActor.assumeIsolated {
        runClaimMode()
    }

default:
    fputs("error: unknown argument '\(args[0])'\nRun with --help for usage.\n", stderr)
    exit(2)
}
