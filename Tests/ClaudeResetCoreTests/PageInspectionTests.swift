import ClaudeResetCore
import Foundation
import XCTest

final class PageInspectionTests: XCTestCase {
    func testOfferPresentSingleMatch() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            hydrated: true,
            signedInEmail: "alice@example.com",
            isLoginPage: false,
            candidates: [
                CandidateControl(text: "Upgrade plan", selector: "[data-vapor-reset-id=\"0\"]"),
                CandidateControl(text: "  Reset   for  free ", selector: "[data-vapor-reset-id=\"1\"]"),
                CandidateControl(text: "Manage billing", selector: "[data-vapor-reset-id=\"2\"]"),
            ]
        )

        let decision = PageInspection.decideAction(
            observation: obs,
            expectedEmail: "ALICE@example.com"
        )
        XCTAssertEqual(decision, .click(selector: "[data-vapor-reset-id=\"1\"]"))
    }

    func testAmbiguousButtons() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            hydrated: true,
            candidates: [
                CandidateControl(text: "Reset for free", selector: "[data-vapor-reset-id=\"0\"]"),
                CandidateControl(text: "Reset for free", selector: "[data-vapor-reset-id=\"1\"]"),
            ]
        )

        let decision = PageInspection.decideAction(observation: obs)
        guard case .notClaimed(let reason) = decision else {
            XCTFail("Expected notClaimed, got \(decision)")
            return
        }
        XCTAssertTrue(reason.contains("Ambiguous"))
    }

    func testWrongEmail() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            hydrated: true,
            signedInEmail: "bob@example.com",
            candidates: [
                CandidateControl(text: "Reset for free", selector: "[data-vapor-reset-id=\"0\"]"),
            ]
        )

        let decision = PageInspection.decideAction(
            observation: obs,
            expectedEmail: "alice@example.com"
        )
        guard case .notClaimed(let reason) = decision else {
            XCTFail("Expected notClaimed, got \(decision)")
            return
        }
        XCTAssertTrue(reason.contains("bob@example.com"))
        XCTAssertTrue(reason.contains("alice@example.com"))
    }

    func testExcludesPaidAndBillingControls() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            hydrated: true,
            candidates: [
                CandidateControl(text: "Upgrade", selector: "#1"),
                CandidateControl(text: "Buy extra usage", selector: "#2"),
                CandidateControl(text: "Billing", selector: "#3"),
                CandidateControl(text: "Extra usage", selector: "#4"),
                CandidateControl(text: "Upgrade to reset for free", selector: "#5"),
                CandidateControl(text: "Reset for free", selector: "#6", disabled: true, visible: true),
                CandidateControl(text: "Reset for free", selector: "#7", disabled: false, visible: false),
            ]
        )

        let decision = PageInspection.decideAction(observation: obs)
        guard case .notOffered = decision else {
            XCTFail("Expected notOffered, got \(decision)")
            return
        }
    }

    func testNotOfferedOnHydratedPage() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            hydrated: true,
            candidates: [
                CandidateControl(text: "Learn more", selector: "#1"),
            ]
        )

        let decision = PageInspection.decideAction(observation: obs)
        guard case .notOffered = decision else {
            XCTFail("Expected notOffered, got \(decision)")
            return
        }
    }

    func testLoginScreenReturnsSimpleNotClaimed() {
        let obs = PageObservation(
            url: "https://claude.ai/login",
            hydrated: true,
            isLoginPage: true,
            candidates: [
                CandidateControl(text: "Continue with email", selector: "#1"),
            ]
        )

        let decision = PageInspection.decideAction(observation: obs)
        guard case .notClaimed(let reason) = decision else {
            XCTFail("Expected notClaimed, got \(decision)")
            return
        }
        XCTAssertTrue(reason.contains("sign-in"))
    }

    func testUnhydratedPageReturnsNotClaimed() {
        let obs = PageObservation(
            url: "https://claude.ai/settings/usage",
            readyState: "loading",
            hydrated: false,
            candidates: []
        )

        let decision = PageInspection.decideAction(observation: obs)
        guard case .notClaimed = decision else {
            XCTFail("Expected notClaimed, got \(decision)")
            return
        }
    }

    func testConfirmDialogDecision() {
        let single = PageInspection.decideConfirmAction(candidates: [
            CandidateControl(text: "Cancel", selector: "#cancel"),
            CandidateControl(text: "Reset for free", selector: "#confirm"),
        ])
        XCTAssertEqual(single, "#confirm")

        let none = PageInspection.decideConfirmAction(candidates: [
            CandidateControl(text: "Cancel", selector: "#cancel"),
            CandidateControl(text: "Buy extra usage", selector: "#buy"),
        ])
        XCTAssertNil(none)
    }

    func testClickControlJSSafelyEncodesSelector() {
        let js = PageInspection.clickControlJS(selector: #"[data-vapor-reset-id="vapor-reset-1"]"#)
        XCTAssertTrue(js.contains("document.querySelector(selector)"))
        XCTAssertTrue(js.contains("el.click()"))
    }
}
