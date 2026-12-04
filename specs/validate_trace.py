#!/usr/bin/env python3
"""Trace validator for specs/ResetClaim.tla.

Validates JSONL execution traces of the Claude weekly reset claim protocol
against the three TLA+ safety invariants:
  1. JournalBeforeClick: clicked <= journal (every click follows a durable journal write)
  2. AtMostOncePerWindow: a key already in journal is never clicked again
  3. OnlyClickUnambiguousVerifiedOffer: clicking only transitions from pageState == "offer_ready"

Supported JSONL events:
  - {"event": "check_journal", "key": "<k>", "present": <bool>}
  - {"event": "inspect_page", "key": "<k>", "page_state": "<state>"}
  - {"event": "record_journal", "key": "<k>", "recorded": <bool>}
  - {"event": "click_reset", "key": "<k>", ...}
  - {"event": "return_result", "key": "<k>", "status": "<status>", ...}
"""

from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable

VALID_PAGE_STATES = frozenset(
    {
        "unhydrated",
        "login",
        "no_offer",
        "ambiguous",
        "wrong_email",
        "offer_ready",
    }
)

VALID_EVENTS = frozenset(
    {
        "check_journal",
        "record_journal",
        "inspect_page",
        "click_reset",
        "return_result",
    }
)

VALID_STATUSES = frozenset(
    {
        "restored",
        "submitted",
        "not_claimed",
        "not_offered",
        "unavailable",
    }
)


class TraceViolation(Exception):
    """Raised when a trace violates a ResetClaim invariant or protocol rule."""

    def __init__(self, invariant: str, line_no: int, message: str) -> None:
        self.invariant = invariant
        self.line_no = line_no
        self.message = message
        super().__init__(f"[{invariant}] line {line_no}: {message}")


@dataclass
class TraceValidatorState:
    journal: set[str] = field(default_factory=set)
    clicked: set[str] = field(default_factory=set)
    click_counts: dict[str, int] = field(default_factory=dict)
    page_state: dict[str, str] = field(default_factory=dict)
    recorded_this_attempt: set[str] = field(default_factory=set)
    clicked_this_attempt: set[str] = field(default_factory=set)
    events_processed: int = 0


def validate_events(events: Iterable[dict[str, Any]]) -> TraceValidatorState:
    """Validate a sequence of parsed trace event dicts."""
    state = TraceValidatorState()

    for line_no, ev in enumerate(events, start=1):
        if not isinstance(ev, dict):
            raise TraceViolation("Protocol", line_no, "event must be a JSON object")

        event_type = ev.get("event")
        if event_type not in VALID_EVENTS:
            raise TraceViolation(
                "Protocol",
                line_no,
                f"unknown event {event_type!r}; expected one of {sorted(VALID_EVENTS)}",
            )

        key = ev.get("key")
        if not isinstance(key, str) or not key.strip():
            raise TraceViolation("Protocol", line_no, f"missing or empty 'key' in {event_type}")

        state.events_processed += 1

        if event_type == "check_journal":
            present = ev.get("present")
            if not isinstance(present, bool):
                raise TraceViolation("Protocol", line_no, "'check_journal' requires boolean 'present'")
            actual_present = key in state.journal
            if present != actual_present:
                raise TraceViolation(
                    "Protocol",
                    line_no,
                    f"check_journal for key={key!r} reported present={present}, "
                    f"but journal state has present={actual_present}",
                )

        elif event_type == "inspect_page":
            ps = ev.get("page_state")
            if ps not in VALID_PAGE_STATES:
                raise TraceViolation(
                    "Protocol",
                    line_no,
                    f"invalid page_state {ps!r}; expected one of {sorted(VALID_PAGE_STATES)}",
                )
            state.page_state[key] = ps

        elif event_type == "record_journal":
            recorded = ev.get("recorded")
            if not isinstance(recorded, bool):
                raise TraceViolation("Protocol", line_no, "'record_journal' requires boolean 'recorded'")
            if recorded:
                if key in state.journal:
                    raise TraceViolation(
                        "AtMostOncePerWindow",
                        line_no,
                        f"record_journal returned recorded=True for already-journaled key={key!r}",
                    )
                state.journal.add(key)
                state.recorded_this_attempt.add(key)
            else:
                # Either already present in journal or failed write (e.g., error=True).
                if not ev.get("error", False) and key not in state.journal:
                    raise TraceViolation(
                        "Protocol",
                        line_no,
                        f"record_journal returned recorded=False without error for absent key={key!r}",
                    )

        elif event_type == "click_reset":
            # Invariant 1: JournalBeforeClick
            if key not in state.journal:
                raise TraceViolation(
                    "JournalBeforeClick",
                    line_no,
                    f"click_reset for key={key!r} occurred before durable journal record",
                )

            # Invariant 2: AtMostOncePerWindow
            if key in state.clicked or state.click_counts.get(key, 0) >= 1:
                raise TraceViolation(
                    "AtMostOncePerWindow",
                    line_no,
                    f"click_reset attempted more than once for key={key!r}",
                )
            if key not in state.recorded_this_attempt:
                raise TraceViolation(
                    "AtMostOncePerWindow",
                    line_no,
                    f"click_reset attempted for key={key!r} which was already in journal from an earlier attempt",
                )

            # Invariant 3: OnlyClickUnambiguousVerifiedOffer
            observed_state = ev.get("page_state", state.page_state.get(key, "unhydrated"))
            if observed_state != "offer_ready" or state.page_state.get(key) != "offer_ready":
                raise TraceViolation(
                    "OnlyClickUnambiguousVerifiedOffer",
                    line_no,
                    f"click_reset for key={key!r} occurred from page_state={state.page_state.get(key)!r} "
                    f"(event page_state={observed_state!r}), expected 'offer_ready'",
                )

            state.clicked.add(key)
            state.click_counts[key] = state.click_counts.get(key, 0) + 1
            state.clicked_this_attempt.add(key)

            # Post-step invariant assertions mirroring ResetClaim.tla
            if not state.clicked.issubset(state.journal):
                raise TraceViolation(
                    "JournalBeforeClick",
                    line_no,
                    "post-condition failed: clicked is not a subset of journal",
                )

        elif event_type == "return_result":
            status = ev.get("status")
            if status not in VALID_STATUSES:
                raise TraceViolation(
                    "Protocol",
                    line_no,
                    f"invalid status {status!r}; expected one of {sorted(VALID_STATUSES)}",
                )
            if status == "submitted" and key not in state.clicked_this_attempt:
                raise TraceViolation(
                    "Protocol",
                    line_no,
                    f"return_result reported 'submitted' for key={key!r} without a click in this attempt",
                )
            # Clear per-attempt transient state.
            state.page_state.pop(key, None)
            state.recorded_this_attempt.discard(key)
            state.clicked_this_attempt.discard(key)

    return state


def validate_jsonl_file(path: Path) -> TraceValidatorState:
    """Load and validate a single JSONL trace file."""
    events: list[dict[str, Any]] = []
    with path.open("r", encoding="utf-8") as fh:
        for line_no, raw in enumerate(fh, start=1):
            stripped = raw.strip()
            if not stripped:
                continue
            try:
                parsed = json.loads(stripped)
            except json.JSONDecodeError as exc:
                raise TraceViolation("Protocol", line_no, f"invalid JSON: {exc}") from exc
            events.append(parsed)
    return validate_events(events)


def _assert_valid(name: str, events: list[dict[str, Any]]) -> None:
    try:
        state = validate_events(events)
    except TraceViolation as exc:
        raise AssertionError(f"Self-test {name!r} expected valid trace, but failed: {exc}") from exc
    if state.events_processed != len(events):
        raise AssertionError(
            f"Self-test {name!r} processed {state.events_processed} events, expected {len(events)}"
        )


def _assert_violation(name: str, events: list[dict[str, Any]], expected_invariant: str) -> None:
    try:
        validate_events(events)
    except TraceViolation as exc:
        if exc.invariant != expected_invariant:
            raise AssertionError(
                f"Self-test {name!r} expected invariant {expected_invariant!r}, got {exc.invariant!r}: {exc}"
            ) from exc
        return
    raise AssertionError(
        f"Self-test {name!r} expected violation of {expected_invariant!r}, but trace passed!"
    )


def run_self_test() -> None:
    """Run built-in positive and negative fault-injection tests."""
    # 1. Valid trace: fresh claim, duplicate retry, and all non-offer states.
    _assert_valid(
        "valid_full_protocol",
        [
            # Successful claim for week 1
            {"event": "check_journal", "key": "acct1:2026-W49", "present": False},
            {"event": "inspect_page", "key": "acct1:2026-W49", "page_state": "unhydrated"},
            {"event": "inspect_page", "key": "acct1:2026-W49", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "acct1:2026-W49", "recorded": True},
            {"event": "click_reset", "key": "acct1:2026-W49", "selector": "#reset"},
            {"event": "return_result", "key": "acct1:2026-W49", "status": "submitted"},
            # Duplicate retry for week 1 -> stopped by journal
            {"event": "check_journal", "key": "acct1:2026-W49", "present": True},
            {"event": "return_result", "key": "acct1:2026-W49", "status": "not_claimed"},
            # Non-offer / safety-blocked states for week 2 -> never recorded or clicked
            {"event": "check_journal", "key": "acct1:2026-W50", "present": False},
            {"event": "inspect_page", "key": "acct1:2026-W50", "page_state": "login"},
            {"event": "return_result", "key": "acct1:2026-W50", "status": "not_claimed"},
            {"event": "check_journal", "key": "acct1:2026-W50", "present": False},
            {"event": "inspect_page", "key": "acct1:2026-W50", "page_state": "wrong_email"},
            {"event": "return_result", "key": "acct1:2026-W50", "status": "not_claimed"},
            {"event": "check_journal", "key": "acct1:2026-W50", "present": False},
            {"event": "inspect_page", "key": "acct1:2026-W50", "page_state": "ambiguous"},
            {"event": "return_result", "key": "acct1:2026-W50", "status": "not_claimed"},
            {"event": "check_journal", "key": "acct1:2026-W50", "present": False},
            {"event": "inspect_page", "key": "acct1:2026-W50", "page_state": "no_offer"},
            {"event": "return_result", "key": "acct1:2026-W50", "status": "not_offered"},
        ],
    )

    # 2. Valid trace: crash after durable journal write, retry refuses to click.
    _assert_valid(
        "valid_crash_after_journal",
        [
            {"event": "check_journal", "key": "acct2:2026-W49", "present": False},
            {"event": "inspect_page", "key": "acct2:2026-W49", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "acct2:2026-W49", "recorded": True},
            {"event": "return_result", "key": "acct2:2026-W49", "status": "not_claimed"},
            {"event": "check_journal", "key": "acct2:2026-W49", "present": True},
            {"event": "return_result", "key": "acct2:2026-W49", "status": "not_claimed"},
        ],
    )

    # 3. Fault: click without journal -> JournalBeforeClick
    _assert_violation(
        "fault_click_without_journal",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "click_reset", "key": "k1"},
        ],
        "JournalBeforeClick",
    )

    # 4. Fault: double click in same attempt -> AtMostOncePerWindow
    _assert_violation(
        "fault_double_click_same_attempt",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
            {"event": "click_reset", "key": "k1"},
        ],
        "AtMostOncePerWindow",
    )

    # 5. Fault: double click across retries -> AtMostOncePerWindow
    _assert_violation(
        "fault_double_click_across_retries",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
            {"event": "return_result", "key": "k1", "status": "submitted"},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "click_reset", "key": "k1"},
        ],
        "AtMostOncePerWindow",
    )

    # 6. Fault: click on already-journaled key after crash -> AtMostOncePerWindow
    _assert_violation(
        "fault_click_after_crash_retry",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "return_result", "key": "k1", "status": "not_claimed"},
            {"event": "inspect_page", "key": "k1", "page_state": "offer_ready"},
            {"event": "record_journal", "key": "k1", "recorded": False},
            {"event": "click_reset", "key": "k1"},
        ],
        "AtMostOncePerWindow",
    )

    # 7. Fault: click on wrong_email -> OnlyClickUnambiguousVerifiedOffer
    _assert_violation(
        "fault_click_wrong_email",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "wrong_email"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
        ],
        "OnlyClickUnambiguousVerifiedOffer",
    )

    # 8. Fault: click on ambiguous offer -> OnlyClickUnambiguousVerifiedOffer
    _assert_violation(
        "fault_click_ambiguous",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "ambiguous"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
        ],
        "OnlyClickUnambiguousVerifiedOffer",
    )

    # 9. Fault: click on login screen -> OnlyClickUnambiguousVerifiedOffer
    _assert_violation(
        "fault_click_login",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "login"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
        ],
        "OnlyClickUnambiguousVerifiedOffer",
    )

    # 10. Fault: click on no_offer -> OnlyClickUnambiguousVerifiedOffer
    _assert_violation(
        "fault_click_no_offer",
        [
            {"event": "check_journal", "key": "k1", "present": False},
            {"event": "inspect_page", "key": "k1", "page_state": "no_offer"},
            {"event": "record_journal", "key": "k1", "recorded": True},
            {"event": "click_reset", "key": "k1"},
        ],
        "OnlyClickUnambiguousVerifiedOffer",
    )

    print("validate_trace.py self-test PASSED (2 valid traces + 8 injected invariant faults verified)")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate ResetClaim JSONL execution traces against TLA+ safety invariants."
    )
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="Run built-in positive and negative invariant fault-injection tests.",
    )
    parser.add_argument(
        "traces",
        nargs="*",
        type=Path,
        help="One or more JSONL trace files to validate.",
    )
    args = parser.parse_args(argv)

    if args.self_test:
        run_self_test()
        if not args.traces:
            return 0

    if not args.traces:
        parser.error("provide at least one trace file or --self-test")

    total_events = 0
    total_clicks = 0
    for trace_path in args.traces:
        try:
            state = validate_jsonl_file(trace_path)
        except TraceViolation as exc:
            print(f"FAIL {trace_path}: {exc}", file=sys.stderr)
            return 1
        total_events += state.events_processed
        total_clicks += len(state.clicked)

    print(
        f"OK validated {len(args.traces)} trace file(s) "
        f"({total_events} events, {total_clicks} verified clicks)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
