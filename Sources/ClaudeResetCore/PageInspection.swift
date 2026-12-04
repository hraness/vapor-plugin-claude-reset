import Foundation

/// A visible interactive button or link discovered on the Claude usage page.
public struct CandidateControl: Codable, Equatable, Sendable {
    public let text: String
    public let selector: String
    public let tagName: String
    public let disabled: Bool
    public let visible: Bool

    public init(
        text: String,
        selector: String,
        tagName: String = "button",
        disabled: Bool = false,
        visible: Bool = true
    ) {
        self.text = text
        self.selector = selector
        self.tagName = tagName
        self.disabled = disabled
        self.visible = visible
    }
}

/// Snapshot of the DOM state returned by `PageInspection.usagePageInspectionJS`.
public struct PageObservation: Codable, Equatable, Sendable {
    public let url: String
    public let readyState: String
    public let hydrated: Bool
    public let signedInEmail: String?
    public let isLoginPage: Bool
    public let candidates: [CandidateControl]
    public let pageTextSample: String?

    public init(
        url: String,
        readyState: String = "complete",
        hydrated: Bool = true,
        signedInEmail: String? = nil,
        isLoginPage: Bool = false,
        candidates: [CandidateControl] = [],
        pageTextSample: String? = nil
    ) {
        self.url = url
        self.readyState = readyState
        self.hydrated = hydrated
        self.signedInEmail = signedInEmail
        self.isLoginPage = isLoginPage
        self.candidates = candidates
        self.pageTextSample = pageTextSample
    }
}

/// Pure decision produced by `PageInspection.decideAction(observation:expectedEmail:)`.
public enum InspectionDecision: Equatable, Sendable {
    case click(selector: String)
    case notOffered(reason: String)
    case notClaimed(reason: String)
}

/// Pure Swift DOM inspection logic and embedded JavaScript snippets for
/// `https://claude.ai/settings/usage`.
public enum PageInspection {
    /// Exact button label required for claiming a free weekly reset (case-insensitive).
    public static let exactOfferLabel = "reset for free"

    /// Substrings that must NEVER be clicked under any circumstances.
    public static let excludedKeywords: [String] = [
        "upgrade",
        "buy",
        "billing",
        "extra usage",
    ]

    /// Normalizes visible control text for exact matching (trim + collapse whitespace + lowercase).
    public static func normalizeText(_ text: String) -> String {
        text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    /// Returns true if a control is an eligible, non-excluded exact `"Reset for free"` target.
    public static func isEligibleResetControl(_ candidate: CandidateControl) -> Bool {
        guard candidate.visible, !candidate.disabled else {
            return false
        }
        let normalized = normalizeText(candidate.text)
        guard !normalized.isEmpty else {
            return false
        }
        for keyword in excludedKeywords where normalized.contains(keyword) {
            return false
        }
        return normalized == exactOfferLabel
    }

    /// Pure decision function mapping a `PageObservation` and optional expected email
    /// to an action.
    ///
    /// Never attempts to bypass login screens or anti-bot challenges; any non-unambiguous
    /// state cleanly returns `.notClaimed` or `.notOffered`.
    public static func decideAction(
        observation: PageObservation,
        expectedEmail: String? = nil
    ) -> InspectionDecision {
        if observation.isLoginPage {
            return .notClaimed(reason: "Claude session requires sign-in")
        }

        if let expectedRaw = expectedEmail?.trimmingCharacters(in: .whitespacesAndNewlines),
           !expectedRaw.isEmpty,
           let actualRaw = observation.signedInEmail?.trimmingCharacters(in: .whitespacesAndNewlines),
           !actualRaw.isEmpty
        {
            if expectedRaw.lowercased() != actualRaw.lowercased() {
                return .notClaimed(
                    reason: "Signed-in account (\(actualRaw)) does not match expected account (\(expectedRaw))"
                )
            }
        }

        let matches = observation.candidates.filter(isEligibleResetControl)

        switch matches.count {
        case 0:
            if !observation.hydrated {
                return .notClaimed(reason: "Claude usage page did not finish loading")
            }
            return .notOffered(reason: "No 'Reset for free' offer found on usage page")
        case 1:
            return .click(selector: matches[0].selector)
        default:
            return .notClaimed(
                reason: "Ambiguous page state: found \(matches.count) 'Reset for free' controls"
            )
        }
    }

    /// Selects an unambiguous confirmation button inside a modal dialog, if one is present.
    public static func decideConfirmAction(candidates: [CandidateControl]) -> String? {
        let matches = candidates.filter(isEligibleResetControl)
        guard matches.count == 1 else {
            return nil
        }
        return matches[0].selector
    }

    /// JavaScript snippet evaluated on `https://claude.ai/settings/usage` to collect a
    /// JSON-serialized `PageObservation`.
    public static let usagePageInspectionJS: String = #"""
    (() => {
      const normalize = (s) => (s || '').replace(/\s+/g, ' ').trim();
      const isVisible = (el) => {
        if (!el) return false;
        const style = window.getComputedStyle(el);
        if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
          return false;
        }
        const rect = el.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0;
      };

      const url = window.location.href || '';
      const pathname = (window.location.pathname || '').toLowerCase();
      const bodyText = normalize(document.body ? document.body.innerText : '');
      const hydrated = document.readyState !== 'loading' && bodyText.length > 20;

      const hasPasswordOrEmailLogin =
        Boolean(document.querySelector('input[type="email"], input[name="email"], input[type="password"]')) &&
        !pathname.startsWith('/settings/usage');
      const isLoginPath =
        pathname.startsWith('/login') ||
        pathname.startsWith('/signin') ||
        pathname.startsWith('/auth');
      const isLoginPage = isLoginPath || hasPasswordOrEmailLogin;

      // Best-effort extraction of signed-in email when visible on the page.
      let signedInEmail = null;
      const emailRegex = /\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/g;
      const emailsFound = new Set();
      const emailMatches = bodyText.match(emailRegex);
      if (emailMatches) {
        for (const match of emailMatches) {
          emailsFound.add(match.toLowerCase());
        }
      }
      if (emailsFound.size === 1) {
        signedInEmail = Array.from(emailsFound)[0];
      }

      const nodes = Array.from(document.querySelectorAll('button, a, [role="button"]'));
      const candidates = [];
      let index = 0;
      for (const el of nodes) {
        const text = normalize(el.innerText || el.textContent || el.getAttribute('aria-label') || '');
        if (!text) continue;
        const visible = isVisible(el);
        const disabled = Boolean(el.disabled || el.getAttribute('aria-disabled') === 'true');
        const marker = `vapor-reset-${index++}`;
        el.setAttribute('data-vapor-reset-id', marker);
        candidates.push({
          text,
          selector: `[data-vapor-reset-id="${marker}"]`,
          tagName: (el.tagName || '').toLowerCase(),
          disabled,
          visible
        });
      }

      return JSON.stringify({
        url,
        readyState: document.readyState || 'loading',
        hydrated,
        signedInEmail,
        isLoginPage,
        candidates,
        pageTextSample: bodyText.slice(0, 240)
      });
    })();
    """#

    /// JavaScript snippet that inspects open modal dialogs for a confirmation button.
    public static let confirmDialogInspectionJS: String = #"""
    (() => {
      const normalize = (s) => (s || '').replace(/\s+/g, ' ').trim();
      const isVisible = (el) => {
        if (!el) return false;
        const style = window.getComputedStyle(el);
        if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
          return false;
        }
        const rect = el.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0;
      };

      const dialogs = Array.from(document.querySelectorAll('[role="dialog"], [aria-modal="true"], dialog'));
      const candidates = [];
      let index = 0;
      for (const dialog of dialogs) {
        if (!isVisible(dialog)) continue;
        const nodes = Array.from(dialog.querySelectorAll('button, a, [role="button"]'));
        for (const el of nodes) {
          const text = normalize(el.innerText || el.textContent || el.getAttribute('aria-label') || '');
          if (!text) continue;
          const visible = isVisible(el);
          const disabled = Boolean(el.disabled || el.getAttribute('aria-disabled') === 'true');
          const marker = `vapor-reset-confirm-${index++}`;
          el.setAttribute('data-vapor-reset-confirm-id', marker);
          candidates.push({
            text,
            selector: `[data-vapor-reset-confirm-id="${marker}"]`,
            tagName: (el.tagName || '').toLowerCase(),
            disabled,
            visible
          });
        }
      }
      return JSON.stringify(candidates);
    })();
    """#

    /// Generates a safe JavaScript snippet that clicks the exact selector once if visible and enabled.
    public static func clickControlJS(selector: String) -> String {
        let encodedSelector: String
        if let data = try? JSONEncoder().encode(selector),
           let json = String(data: data, encoding: .utf8)
        {
            encodedSelector = json
        } else {
            encodedSelector = "\"\""
        }

        return """
        (() => {
          const selector = \(encodedSelector);
          if (!selector) return false;
          const el = document.querySelector(selector);
          if (!el) return false;
          if (el.disabled || el.getAttribute('aria-disabled') === 'true') return false;
          const style = window.getComputedStyle(el);
          if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
            return false;
          }
          el.click();
          return true;
        })();
        """
    }
}
