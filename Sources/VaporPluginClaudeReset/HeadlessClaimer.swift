import AppKit
import ClaudeResetCore
import Foundation
import WebKit

/// Offscreen `WKWebView` runner that loads `https://claude.ai/settings/usage`
/// inside an account's isolated `WKWebsiteDataStore(forIdentifier:)`, waits for
/// SPA hydration, writes the idempotency journal *before* clicking `"Reset for free"`,
/// clicks it once, and handles an optional confirmation dialog.
@MainActor
final class HeadlessClaimer: NSObject, WKNavigationDelegate {
    private let request: PluginActionRequest
    private let journal: ResetJournal
    private let claimURL: String
    private let hydrationTimeoutSecs: TimeInterval
    private let pollIntervalSecs: TimeInterval
    private let settledGraceSecs: TimeInterval

    private var webView: WKWebView?
    private var navigationFinished = false
    private var navigationError: String?
    private var result: PluginActionResponse?
    private var task: Task<Void, Never>?

    init(
        request: PluginActionRequest,
        journal: ResetJournal = ResetJournal(),
        hydrationTimeoutSecs: TimeInterval = 20.0,
        pollIntervalSecs: TimeInterval = 0.5,
        settledGraceSecs: TimeInterval = 4.0
    ) {
        self.request = request
        self.journal = journal
        self.claimURL = request.resolvedClaimURL
        self.hydrationTimeoutSecs = hydrationTimeoutSecs
        self.pollIntervalSecs = pollIntervalSecs
        self.settledGraceSecs = settledGraceSecs
        super.init()
    }

    /// Executes the claim inside a background `NSApplication` runloop (never steals focus).
    func run() -> PluginActionResponse {
        guard let url = URL(string: claimURL) else {
            return .unavailable(reason: "Invalid claim URL: \(claimURL)", claimURL: claimURL)
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let storeId = StoreId.uuid(for: request.account.id)
        let dataStore = WKWebsiteDataStore(forIdentifier: storeId)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 900), configuration: config)
        webView.navigationDelegate = self
        self.webView = webView

        webView.load(URLRequest(url: url))

        self.task = Task { @MainActor [weak self] in
            guard let self else { return }
            let response = await self.driveClaimFlow()
            self.finish(with: response)
        }

        app.run()
        return result ?? .notClaimed(reason: "Claimer exited without a result", claimURL: claimURL)
    }

    private func finish(with response: PluginActionResponse) {
        self.result = response
        self.webView?.stopLoading()
        self.webView?.navigationDelegate = nil
        NSApplication.shared.stop(nil)

        // Post a synthetic event so `NSApplication.run()` exits immediately.
        let event = NSEvent.otherEvent(
            with: .applicationDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 0,
            data1: 0,
            data2: 0
        )
        if let event {
            NSApplication.shared.postEvent(event, atStart: true)
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationFinished = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationError = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        let nsError = error as NSError
        // Ignore cancelled navigations caused by SPA redirects.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        navigationError = error.localizedDescription
    }

    // MARK: - Inspection & Claim Flow

    private func driveClaimFlow() async -> PluginActionResponse {
        let deadline = Date().addingTimeInterval(hydrationTimeoutSecs)
        var firstHydratedAt: Date?
        var lastDecision: InspectionDecision = .notClaimed(reason: "Timed out waiting for Claude usage page")

        while Date() < deadline {
            if let navigationError {
                return .notClaimed(
                    reason: "Failed to load Claude usage page: \(navigationError)",
                    claimURL: claimURL
                )
            }

            if let observation = await inspectPage() {
                let decision = PageInspection.decideAction(
                    observation: observation,
                    expectedEmail: request.account.expectedEmail
                )
                lastDecision = decision

                switch decision {
                case .click(let selector):
                    return await recordAndClick(selector: selector)

                case .notClaimed(let reason):
                    if observation.isLoginPage && (navigationFinished || observation.hydrated) {
                        return .notClaimed(reason: reason, claimURL: claimURL)
                    }
                    if reason.hasPrefix("Signed-in account") || reason.hasPrefix("Ambiguous page state") {
                        return .notClaimed(reason: reason, claimURL: claimURL)
                    }

                case .notOffered(let reason):
                    if observation.hydrated {
                        if firstHydratedAt == nil {
                            firstHydratedAt = Date()
                        }
                        if let hydratedAt = firstHydratedAt,
                           navigationFinished,
                           Date().timeIntervalSince(hydratedAt) >= settledGraceSecs
                        {
                            return .notOffered(reason: reason, claimURL: claimURL)
                        }
                    }
                }
            }

            try? await Task.sleep(nanoseconds: UInt64(pollIntervalSecs * 1_000_000_000))
        }

        switch lastDecision {
        case .click(let selector):
            return await recordAndClick(selector: selector)
        case .notOffered(let reason):
            return .notOffered(reason: reason, claimURL: claimURL)
        case .notClaimed(let reason):
            return .notClaimed(reason: reason, claimURL: claimURL)
        }
    }

    private func recordAndClick(selector: String) async -> PluginActionResponse {
        let entry = JournalEntry(
            idempotencyKey: request.idempotencyKey,
            accountId: request.account.id,
            claimURL: claimURL,
            status: ClaimResetStatus.submitted.rawValue
        )

        do {
            let recorded = try journal.recordIfAbsent(entry)
            guard recorded else {
                return .notClaimed(
                    reason: "Reset already recorded for idempotency key \(request.idempotencyKey)",
                    claimURL: claimURL
                )
            }
        } catch {
            return .unavailable(
                reason: "Failed to persist idempotency journal before click: \(error)",
                claimURL: claimURL
            )
        }

        let clicked = await click(selector: selector)
        guard clicked else {
            return .notClaimed(
                reason: "Failed to click 'Reset for free' button",
                claimURL: claimURL
            )
        }

        // Wait briefly for an optional confirmation modal and click its exact "Reset for free" button if shown.
        await handleConfirmationDialogIfPresent()

        // Allow the outgoing claim network request a brief window to flush.
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        return .submitted(
            reason: "Clicked 'Reset for free' on Claude usage page",
            claimURL: claimURL
        )
    }

    private func handleConfirmationDialogIfPresent() async {
        let confirmDeadline = Date().addingTimeInterval(3.0)
        while Date() < confirmDeadline {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let candidates = await inspectConfirmDialog(),
                  let confirmSelector = PageInspection.decideConfirmAction(candidates: candidates)
            else {
                continue
            }
            _ = await click(selector: confirmSelector)
            return
        }
    }

    private func inspectPage() async -> PageObservation? {
        guard let webView else { return nil }
        do {
            let raw = try await webView.evaluateJavaScript(PageInspection.usagePageInspectionJS)
            guard let jsonString = raw as? String,
                  let data = jsonString.data(using: .utf8)
            else {
                return nil
            }
            return try JSONDecoder().decode(PageObservation.self, from: data)
        } catch {
            return nil
        }
    }

    private func inspectConfirmDialog() async -> [CandidateControl]? {
        guard let webView else { return nil }
        do {
            let raw = try await webView.evaluateJavaScript(PageInspection.confirmDialogInspectionJS)
            guard let jsonString = raw as? String,
                  let data = jsonString.data(using: .utf8)
            else {
                return nil
            }
            return try JSONDecoder().decode([CandidateControl].self, from: data)
        } catch {
            return nil
        }
    }

    private func click(selector: String) async -> Bool {
        guard let webView else { return nil != nil }
        do {
            let raw = try await webView.evaluateJavaScript(PageInspection.clickControlJS(selector: selector))
            if let boolVal = raw as? Bool {
                return boolVal
            }
            if let numVal = raw as? NSNumber {
                return numVal.boolValue
            }
            return false
        } catch {
            return false
        }
    }
}
