import ClaudeResetCore
import Foundation
import XCTest

/// Deterministic SplitMix64 PRNG for seeded simulation testing.
private struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        return Int(next() % UInt64(upperBound))
    }

    mutating func nextBool(percent: Int) -> Bool {
        nextInt(upperBound: 100) < percent
    }
}

private enum SimulatedPageScenario: String, CaseIterable {
    case offerReady = "offer_ready"
    case wrongEmail = "wrong_email"
    case ambiguous = "ambiguous"
    case noOffer = "no_offer"
    case login = "login"
    case unhydrated = "unhydrated"
}

private struct SimulationSummary {
    var totalAttempts = 0
    var totalClicks = 0
    var duplicateRejections = 0
    var crashAfterJournalCount = 0
    var scenarioCounts: [SimulatedPageScenario: Int] = [:]
}

final class SimulationTests: XCTestCase {
    private static let seedCount = 100
    private static let attemptsPerSeed = 50

    private static let accounts = [
        "alice@example.com",
        "bob@example.com",
        "carol@example.com",
    ]

    private static let weeklyWindows = [
        "2026-W48",
        "2026-W49",
        "2026-W50",
        "2026-W51",
        "2026-W52",
    ]

    private static let distractorLabels = [
        "Upgrade plan",
        "Upgrade to Max",
        "Buy extra usage",
        "Manage billing",
        "Billing settings",
        "Extra usage",
        "Upgrade to reset for free",
        "Learn more",
        "View usage history",
    ]

    private static let validOfferLabels = [
        "Reset for free",
        "reset for free",
        "RESET FOR FREE",
        "  Reset   for  free ",
        "\nReset\tfor free\n",
    ]

    func testSeededResetClaimSimulationAndTraceValidation() throws {
        let rootTempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vapor-claude-reset-sim-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootTempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootTempDir) }

        var aggregate = SimulationSummary()
        var traceFiles: [URL] = []
        traceFiles.reserveCapacity(Self.seedCount)

        for seedIndex in 0..<Self.seedCount {
            let seed = UInt64(0x5EED_CAFE_0000_0000) &+ UInt64(seedIndex) &+ 1
            let journalURL = rootTempDir.appendingPathComponent("journal-\(seedIndex).json")
            let traceURL = rootTempDir.appendingPathComponent("trace-\(seedIndex).jsonl")

            let (lines, summary) = try runSeededSimulation(
                seed: seed,
                attempts: Self.attemptsPerSeed,
                journalURL: journalURL
            )

            let payload = lines.joined(separator: "\n") + "\n"
            try payload.write(to: traceURL, atomically: true, encoding: .utf8)
            traceFiles.append(traceURL)

            aggregate.totalAttempts += summary.totalAttempts
            aggregate.totalClicks += summary.totalClicks
            aggregate.duplicateRejections += summary.duplicateRejections
            aggregate.crashAfterJournalCount += summary.crashAfterJournalCount
            for (scenario, count) in summary.scenarioCounts {
                aggregate.scenarioCounts[scenario, default: 0] += count
            }
        }

        // Verify broad coverage across all 5,000 simulated claim attempts.
        XCTAssertEqual(aggregate.totalAttempts, Self.seedCount * Self.attemptsPerSeed)
        XCTAssertGreaterThan(aggregate.totalClicks, 0)
        XCTAssertGreaterThan(aggregate.duplicateRejections, 0)
        XCTAssertGreaterThan(aggregate.crashAfterJournalCount, 0)
        for scenario in SimulatedPageScenario.allCases {
            XCTAssertGreaterThan(
                aggregate.scenarioCounts[scenario, default: 0],
                0,
                "Expected scenario \(scenario.rawValue) to be exercised"
            )
        }

        // Validate all 100 generated traces against specs/validate_trace.py.
        let validatorURL = repoRootURL().appendingPathComponent("specs/validate_trace.py")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: validatorURL.path),
            "Missing trace validator at \(validatorURL.path)"
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", validatorURL.path] + traceFiles.map(\.path)

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

        XCTAssertEqual(
            process.terminationStatus,
            0,
            "Trace validator failed (exit \(process.terminationStatus))\nstdout: \(stdout)\nstderr: \(stderr)"
        )
        XCTAssertTrue(
            stdout.contains("OK validated \(Self.seedCount) trace file(s)"),
            "Unexpected validator output: \(stdout)"
        )
    }

    func testSimulationIsDeterministicForSameSeed() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vapor-claude-reset-det-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let (run1, _) = try runSeededSimulation(
            seed: 42,
            attempts: Self.attemptsPerSeed,
            journalURL: dir.appendingPathComponent("journal-a.json")
        )
        let (run2, _) = try runSeededSimulation(
            seed: 42,
            attempts: Self.attemptsPerSeed,
            journalURL: dir.appendingPathComponent("journal-b.json")
        )

        XCTAssertEqual(run1, run2)
    }

    // MARK: - Simulation Engine

    private func runSeededSimulation(
        seed: UInt64,
        attempts: Int,
        journalURL: URL
    ) throws -> ([String], SimulationSummary) {
        var rng = SplitMix64(seed: seed)
        let journal = ResetJournal(fileURL: journalURL)

        var journaledKeys = Set<String>()
        var clickedKeys = Set<String>()
        var clickCounts: [String: Int] = [:]
        var traceLines: [String] = []
        var summary = SimulationSummary()

        for attempt in 0..<attempts {
            summary.totalAttempts += 1

            let account = Self.accounts[rng.nextInt(upperBound: Self.accounts.count)]
            let week = Self.weeklyWindows[rng.nextInt(upperBound: Self.weeklyWindows.count)]
            let key = "claude:\(account):\(week)"

            // Step 1: Check journal before inspecting page (mirrors main.swift fast path).
            let alreadyRecorded = try journal.contains(idempotencyKey: key)
            XCTAssertEqual(
                alreadyRecorded,
                journaledKeys.contains(key),
                "seed=\(seed) attempt=\(attempt): disk journal diverged from simulation model"
            )
            traceLines.append(encodeEvent([
                "event": "check_journal",
                "key": key,
                "present": alreadyRecorded,
            ]))

            // Exercise both early journal exit (70%) and late recordIfAbsent race rejection (30%).
            if alreadyRecorded && rng.nextBool(percent: 70) {
                summary.duplicateRejections += 1
                traceLines.append(encodeEvent([
                    "event": "return_result",
                    "key": key,
                    "status": ClaimResetStatus.notClaimed.rawValue,
                    "reason": "Already recorded in journal",
                ]))
                continue
            }

            // Step 2: Generate a randomized DOM observation and run PageInspection.decideAction.
            let (scenario, observation) = generateObservation(expectedEmail: account, rng: &rng)
            summary.scenarioCounts[scenario, default: 0] += 1

            traceLines.append(encodeEvent([
                "event": "inspect_page",
                "key": key,
                "page_state": scenario.rawValue,
            ]))

            let decision = PageInspection.decideAction(
                observation: observation,
                expectedEmail: account
            )

            // Assert OnlyClickUnambiguousVerifiedOffer at the pure decision layer.
            switch (scenario, decision) {
            case (.offerReady, .click(let selector)):
                // Step 3: Persist journal entry BEFORE clicking.
                let entry = JournalEntry(
                    idempotencyKey: key,
                    accountId: account,
                    recordedAtSecs: 1_764_900_000 + UInt64(attempt)
                )
                let recorded = try journal.recordIfAbsent(entry)
                traceLines.append(encodeEvent([
                    "event": "record_journal",
                    "key": key,
                    "recorded": recorded,
                ]))

                if !recorded {
                    // Key was already in journal (late duplicate guard) -> MUST NOT click.
                    XCTAssertTrue(
                        journaledKeys.contains(key),
                        "seed=\(seed) attempt=\(attempt): recordIfAbsent returned false for unrecorded key"
                    )
                    summary.duplicateRejections += 1
                    traceLines.append(encodeEvent([
                        "event": "return_result",
                        "key": key,
                        "status": ClaimResetStatus.notClaimed.rawValue,
                        "reason": "Duplicate idempotency key rejected before click",
                    ]))
                    continue
                }

                XCTAssertFalse(
                    journaledKeys.contains(key),
                    "seed=\(seed) attempt=\(attempt): recordIfAbsent returned true for already-journaled key"
                )
                journaledKeys.insert(key)

                // Simulate occasional crash or click failure after durable journal write.
                if rng.nextBool(percent: 15) {
                    summary.crashAfterJournalCount += 1
                    traceLines.append(encodeEvent([
                        "event": "return_result",
                        "key": key,
                        "status": ClaimResetStatus.notClaimed.rawValue,
                        "reason": "Simulated crash after durable journal write",
                    ]))
                    continue
                }

                // Step 4: Assert all three TLA+ safety invariants immediately before clicking.
                // 1. JournalBeforeClick
                XCTAssertTrue(
                    try journal.contains(idempotencyKey: key),
                    "seed=\(seed) attempt=\(attempt): JournalBeforeClick violated on disk"
                )
                XCTAssertTrue(
                    journaledKeys.contains(key),
                    "seed=\(seed) attempt=\(attempt): JournalBeforeClick violated in model"
                )
                // 2. AtMostOncePerWindow
                XCTAssertFalse(
                    clickedKeys.contains(key),
                    "seed=\(seed) attempt=\(attempt): AtMostOncePerWindow violated for \(key)"
                )
                XCTAssertEqual(
                    clickCounts[key, default: 0],
                    0,
                    "seed=\(seed) attempt=\(attempt): clickCount > 0 before click for \(key)"
                )
                // 3. OnlyClickUnambiguousVerifiedOffer
                XCTAssertEqual(
                    scenario,
                    .offerReady,
                    "seed=\(seed) attempt=\(attempt): OnlyClickUnambiguousVerifiedOffer violated"
                )

                clickedKeys.insert(key)
                clickCounts[key, default: 0] += 1
                summary.totalClicks += 1

                XCTAssertTrue(
                    clickedKeys.isSubset(of: journaledKeys),
                    "seed=\(seed) attempt=\(attempt): post-click JournalBeforeClick violated"
                )

                traceLines.append(encodeEvent([
                    "event": "click_reset",
                    "key": key,
                    "selector": selector,
                    "page_state": scenario.rawValue,
                ]))
                traceLines.append(encodeEvent([
                    "event": "return_result",
                    "key": key,
                    "status": ClaimResetStatus.submitted.rawValue,
                ]))

            case (.noOffer, .notOffered(let reason)):
                traceLines.append(encodeEvent([
                    "event": "return_result",
                    "key": key,
                    "status": ClaimResetStatus.notOffered.rawValue,
                    "reason": reason,
                ]))

            case (.wrongEmail, .notClaimed(let reason)),
                 (.ambiguous, .notClaimed(let reason)),
                 (.login, .notClaimed(let reason)),
                 (.unhydrated, .notClaimed(let reason)):
                traceLines.append(encodeEvent([
                    "event": "return_result",
                    "key": key,
                    "status": ClaimResetStatus.notClaimed.rawValue,
                    "reason": reason,
                ]))

            default:
                XCTFail(
                    "seed=\(seed) attempt=\(attempt): unexpected decision \(decision) for scenario \(scenario.rawValue)"
                )
            }
        }

        // End-of-seed postconditions: reload journal from disk and verify invariants.
        XCTAssertTrue(clickedKeys.isSubset(of: journaledKeys))
        for (key, count) in clickCounts {
            XCTAssertLessThanOrEqual(count, 1, "AtMostOncePerWindow violated for \(key)")
        }
        let reloaded = ResetJournal(fileURL: journalURL)
        let persistedKeys = Set(try reloaded.load().entries.keys)
        XCTAssertEqual(persistedKeys, journaledKeys)

        return (traceLines, summary)
    }

    private func generateObservation(
        expectedEmail: String,
        rng: inout SplitMix64
    ) -> (SimulatedPageScenario, PageObservation) {
        let roll = rng.nextInt(upperBound: 100)
        let scenario: SimulatedPageScenario
        if roll < 30 {
            scenario = .offerReady
        } else if roll < 45 {
            scenario = .wrongEmail
        } else if roll < 60 {
            scenario = .ambiguous
        } else if roll < 75 {
            scenario = .noOffer
        } else if roll < 90 {
            scenario = .login
        } else {
            scenario = .unhydrated
        }

        var candidates: [CandidateControl] = []
        let distractorCount = rng.nextInt(upperBound: 4)
        for i in 0..<distractorCount {
            let label = Self.distractorLabels[rng.nextInt(upperBound: Self.distractorLabels.count)]
            candidates.append(
                CandidateControl(
                    text: label,
                    selector: "[data-vapor-reset-id=\"d-\(i)\"]"
                )
            )
        }

        // Optionally sprinkle disabled or hidden "Reset for free" controls that must be ignored.
        if rng.nextBool(percent: 35) {
            candidates.append(
                CandidateControl(
                    text: "Reset for free",
                    selector: "[data-vapor-reset-id=\"disabled\"]",
                    disabled: true,
                    visible: true
                )
            )
        }
        if rng.nextBool(percent: 35) {
            candidates.append(
                CandidateControl(
                    text: "Reset for free",
                    selector: "[data-vapor-reset-id=\"hidden\"]",
                    disabled: false,
                    visible: false
                )
            )
        }

        let matchingEmail: String? = rng.nextBool(percent: 80) ? expectedEmail.uppercased() : nil

        switch scenario {
        case .offerReady:
            let label = Self.validOfferLabels[rng.nextInt(upperBound: Self.validOfferLabels.count)]
            candidates.append(
                CandidateControl(
                    text: label,
                    selector: "[data-vapor-reset-id=\"offer-0\"]"
                )
            )
            return (
                .offerReady,
                PageObservation(
                    url: ClaimResetConstants.defaultClaimURL,
                    hydrated: true,
                    signedInEmail: matchingEmail,
                    isLoginPage: false,
                    candidates: candidates
                )
            )

        case .wrongEmail:
            let otherEmails = Self.accounts.filter { $0 != expectedEmail }
            let wrongEmail = otherEmails[rng.nextInt(upperBound: otherEmails.count)]
            candidates.append(
                CandidateControl(
                    text: "Reset for free",
                    selector: "[data-vapor-reset-id=\"offer-wrong-email\"]"
                )
            )
            return (
                .wrongEmail,
                PageObservation(
                    url: ClaimResetConstants.defaultClaimURL,
                    hydrated: true,
                    signedInEmail: wrongEmail,
                    isLoginPage: false,
                    candidates: candidates
                )
            )

        case .ambiguous:
            let dupCount = 2 + rng.nextInt(upperBound: 2)
            for i in 0..<dupCount {
                candidates.append(
                    CandidateControl(
                        text: "Reset for free",
                        selector: "[data-vapor-reset-id=\"ambig-\(i)\"]"
                    )
                )
            }
            return (
                .ambiguous,
                PageObservation(
                    url: ClaimResetConstants.defaultClaimURL,
                    hydrated: true,
                    signedInEmail: matchingEmail,
                    isLoginPage: false,
                    candidates: candidates
                )
            )

        case .noOffer:
            return (
                .noOffer,
                PageObservation(
                    url: ClaimResetConstants.defaultClaimURL,
                    hydrated: true,
                    signedInEmail: matchingEmail,
                    isLoginPage: false,
                    candidates: candidates
                )
            )

        case .login:
            // Even if a decoy "Reset for free" control appears on a login screen, it must never be clicked.
            if rng.nextBool(percent: 50) {
                candidates.append(
                    CandidateControl(
                        text: "Reset for free",
                        selector: "[data-vapor-reset-id=\"login-decoy\"]"
                    )
                )
            }
            return (
                .login,
                PageObservation(
                    url: "https://claude.ai/login",
                    hydrated: true,
                    signedInEmail: nil,
                    isLoginPage: true,
                    candidates: candidates
                )
            )

        case .unhydrated:
            return (
                .unhydrated,
                PageObservation(
                    url: ClaimResetConstants.defaultClaimURL,
                    readyState: "loading",
                    hydrated: false,
                    signedInEmail: nil,
                    isLoginPage: false,
                    candidates: []
                )
            )
        }
    }

    private func encodeEvent(_ dict: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys])
        return String(data: data, encoding: .utf8)!
    }

    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // ClaudeResetCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }
}
