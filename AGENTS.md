# Claude reset helper (`vapor-plugin-claude-reset`): agent and engineering guidelines

`vapor-plugin-claude-reset` (`vaportown/vapor-plugin-claude-reset`) is an optional macOS 14+ Vapor capability plugin (`claim_reset:claude`) that claims Claude's `Reset for free` offer on `claude.ai` inside a per-account `WKWebsiteDataStore`.

## Verification & architecture

- **`Sources/ClaudeResetCore/`**: Pure Foundation state machine, JSON stdin/stdout plugin contract (`PluginActionRequest` and `PluginActionResponse`), atomic `flock` idempotency journal (`~/.local/state/vapor/claude-reset-journal.json`), and trace emitter.
- **`Sources/VaporPluginClaudeReset/`**: macOS 14+ WebKit executable (`VaporClaudeReset.app` / `vapor-plugin-claude-reset`) mapping each Vapor account ID to an isolated `WKWebsiteDataStore` so sign-ins never mix with each other or with personal browsers.
- **Hard safety invariants**:
  - Never bypass sign-in screens, 2FA prompts, or CAPTCHAs; return `not_claimed` or `unavailable` immediately when user verification is required.
  - Verify the signed-in email matches the requested Vapor account label before inspecting controls.
  - Record the idempotency key in the `flock`-guarded journal **before** clicking (`JournalBeforeClick`), and click only a single unambiguous `Reset for free` button (`OnlyClickUnambiguousVerifiedOffer`). Never click Upgrade, Buy, Billing, or Extra usage controls.
  - Headless claim runs must never steal window focus on macOS (`login <account>` is the only interactive window flow).

Run the check suite before committing:

```bash
bash scripts/verify-repo.sh
bash scripts/check-budgets.sh
bash specs/check.sh
```

- `scripts/verify-repo.sh` enforces 40-SHA GitHub Action pins, explicit workflow `permissions:`, and zero hardcoded `/Users/` paths in `Sources/`.
- `scripts/check-budgets.sh` compiles with `-warnings-as-errors` and enforces the warm `swift_test_ms` budget in `budgets.json` (including 100-seed deterministic simulation in `Tests/ClaudeResetCoreTests/SimulationTests.swift`).
- `specs/check.sh` runs `specs/validate_trace.py --self-test` and TLC model checking on `specs/ResetClaim.tla` when `java` and `tla2tools.jar` are installed.

## Writing and documentation standards (`WRITING.md` & `STYLE.md`)

All coding and writing agents must read and obey synced [`WRITING.md`](WRITING.md) and [`STYLE.md`](STYLE.md) (canonical source in `vaportown/.github`) before touching any copy, `README.md`, `docs/*.md`, `CHANGELOG.md`, or CLI help and error text:

- **Builder-to-builder register:** Lead with what the helper does in concrete developer English, state the mechanism and Anthropic consumer-terms boundary directly, and show executable CLI commands immediately.
- **Punctuation and casing:** Zero em dashes (`U+2014`) in authored prose, Oxford comma everywhere (`Claude Code, Codex, and Antigravity`), sentence case for headings and table headers, and zero exclamation marks or all-caps emphasis.
- **Banned lexicon:** Never use AI-slop vocabulary (*delve, seamless, seamlessly, robust, powerful, unlock, empower, elevate, landscape, harness* as a verb, *battle-tested, first-class*), filler intensifiers (*simply, just, easily, effortlessly, cleanly, genuinely, really*), self-grading adjectives (*calm, honest, plain, clear, real, checked, lightweight, thoughtful*), or PR-diff markers (*now, no longer, still, existing, formerly, v0.2*) outside `CHANGELOG.md`.
- **Backstage vs. frontstage:** Keep TLA+ invariant identifiers (`JournalBeforeClick`, `AtMostOncePerWindow`, `OnlyClickUnambiguousVerifiedOffer`) in `## Verification & architecture`, never in the README hero opening.
- **Canonical names and URLs:** Write `Vapor` and `Claude reset helper` in prose (`vapor-plugin-claude-reset` for the CLI binary). Point every repository and raw asset URL to `vaportown/*` (never `hraness/*`).
