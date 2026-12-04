---- MODULE ResetClaim ----
(***************************************************************************)
(* Formal TLA+ specification of the Claude weekly reset claim protocol     *)
(* implemented by vapor-plugin-claude-reset.                               *)
(*                                                                         *)
(* Key safety guarantees:                                                  *)
(*   1. JournalBeforeClick: every click is preceded by a durable journal   *)
(*      record for that weekly window's idempotency key.                   *)
(*   2. AtMostOncePerWindow: a key already in the journal is never clicked *)
(*      again, even across crashes, retries, or duplicate requests.        *)
(*   3. OnlyClickUnambiguousVerifiedOffer: clicking only occurs from       *)
(*      pageState = "offer_ready" (hydrated, non-login, verified email,    *)
(*      single unambiguous "Reset for free" control).                      *)
(***************************************************************************)

EXTENDS Naturals, FiniteSets

CONSTANT Keys

VARIABLES
    journal,            \* Set of idempotency keys durably recorded in the journal
    clicked,            \* Set of idempotency keys whose reset button was clicked
    pageState,          \* Observed DOM state of the current claim attempt
    result,             \* Outcome status of the current/last claim attempt
    activeKey,          \* Current attempt's idempotency key, or "none" when idle
    recordedThisAttempt,\* Whether the current attempt newly inserted activeKey
    clickCount,         \* Number of clicks performed per idempotency key
    clickObservedState  \* pageState at the moment each key was clicked

vars == <<
    journal,
    clicked,
    pageState,
    result,
    activeKey,
    recordedThisAttempt,
    clickCount,
    clickObservedState
>>

PageStates == {
    "unhydrated",
    "login",
    "no_offer",
    "ambiguous",
    "wrong_email",
    "offer_ready"
}

Results == {
    "pending",
    "submitted",
    "not_claimed",
    "not_offered",
    "unavailable"
}

TypeOK ==
    /\ journal \subseteq Keys
    /\ clicked \subseteq Keys
    /\ pageState \in PageStates
    /\ result \in Results
    /\ activeKey \in Keys \cup {"none"}
    /\ recordedThisAttempt \in BOOLEAN
    /\ clickCount \in [Keys -> 0..1]
    /\ clickObservedState \in [Keys -> PageStates \cup {"none"}]

Init ==
    /\ journal = {}
    /\ clicked = {}
    /\ pageState = "unhydrated"
    /\ result = "pending"
    /\ activeKey = "none"
    /\ recordedThisAttempt = FALSE
    /\ clickCount = [k \in Keys |-> 0]
    /\ clickObservedState = [k \in Keys |-> "none"]

\* Begin a new claim_reset attempt for idempotency key k.
StartAttempt(k) ==
    /\ activeKey = "none"
    /\ activeKey' = k
    /\ pageState' = "unhydrated"
    /\ result' = "pending"
    /\ recordedThisAttempt' = FALSE
    /\ UNCHANGED <<journal, clicked, clickCount, clickObservedState>>

\* Early or pre-click journal check detects k is already recorded -> never click.
CheckJournalHit(k) ==
    /\ activeKey = k
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ k \in journal
    /\ result' = "not_claimed"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ recordedThisAttempt' = FALSE
    /\ UNCHANGED <<journal, clicked, clickCount, clickObservedState>>

\* Inspect the Claude usage page DOM and classify its state.
InspectPage(s) ==
    /\ activeKey \in Keys
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ s \in PageStates
    /\ pageState' = s
    /\ UNCHANGED <<journal, clicked, result, activeKey, recordedThisAttempt, clickCount, clickObservedState>>

\* Non-claimable page states terminate cleanly without writing journal or clicking.
AbortNonClaimable ==
    /\ activeKey \in Keys
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ pageState \in {"unhydrated", "login", "ambiguous", "wrong_email"}
    /\ result' = "not_claimed"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ UNCHANGED <<journal, clicked, recordedThisAttempt, clickCount, clickObservedState>>

\* Hydrated page with no "Reset for free" offer terminates with not_offered.
ReturnNotOffered ==
    /\ activeKey \in Keys
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ pageState = "no_offer"
    /\ result' = "not_offered"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ UNCHANGED <<journal, clicked, recordedThisAttempt, clickCount, clickObservedState>>

\* Durable journal write fails -> return unavailable and never click.
JournalWriteFailed ==
    /\ activeKey \in Keys
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ pageState = "offer_ready"
    /\ activeKey \notin journal
    /\ result' = "unavailable"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ UNCHANGED <<journal, clicked, recordedThisAttempt, clickCount, clickObservedState>>

\* Atomically record idempotency key in journal BEFORE clicking.
RecordJournal(k) ==
    /\ activeKey = k
    /\ result = "pending"
    /\ ~recordedThisAttempt
    /\ pageState = "offer_ready"
    /\ k \notin journal
    /\ journal' = journal \cup {k}
    /\ recordedThisAttempt' = TRUE
    /\ UNCHANGED <<clicked, pageState, result, activeKey, clickCount, clickObservedState>>

\* Crash or click failure after durable journal write: future retries will see
\* k \in journal and refuse to click again (at-most-once semantics).
CrashAfterJournal(k) ==
    /\ activeKey = k
    /\ result = "pending"
    /\ recordedThisAttempt
    /\ k \in journal
    /\ k \notin clicked
    /\ result' = "not_claimed"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ recordedThisAttempt' = FALSE
    /\ UNCHANGED <<journal, clicked, clickCount, clickObservedState>>

\* Perform the single reset click only after durable journal write and verified offer_ready.
ClickReset(k) ==
    /\ activeKey = k
    /\ result = "pending"
    /\ recordedThisAttempt
    /\ pageState = "offer_ready"
    /\ k \in journal
    /\ k \notin clicked
    /\ clicked' = clicked \cup {k}
    /\ clickCount' = [clickCount EXCEPT ![k] = @ + 1]
    /\ clickObservedState' = [clickObservedState EXCEPT ![k] = pageState]
    /\ result' = "submitted"
    /\ activeKey' = "none"
    /\ pageState' = "unhydrated"
    /\ recordedThisAttempt' = FALSE
    /\ UNCHANGED <<journal>>

Next ==
    \/ \E k \in Keys :
        \/ StartAttempt(k)
        \/ CheckJournalHit(k)
        \/ RecordJournal(k)
        \/ CrashAfterJournal(k)
        \/ ClickReset(k)
    \/ \E s \in PageStates : InspectPage(s)
    \/ AbortNonClaimable
    \/ ReturnNotOffered
    \/ JournalWriteFailed

Spec == Init /\ [][Next]_vars

(***************************************************************************)
(* Safety Invariants                                                       *)
(***************************************************************************)

\* Every clicked key must already be durably recorded in the journal.
JournalBeforeClick ==
    clicked \subseteq journal

\* No idempotency key is ever clicked more than once across any window/retry.
AtMostOncePerWindow ==
    \A k \in Keys :
        /\ clickCount[k] <= 1
        /\ (k \in clicked => clickCount[k] = 1)

\* Every click must have occurred from pageState = "offer_ready".
OnlyClickUnambiguousVerifiedOffer ==
    \A k \in clicked : clickObservedState[k] = "offer_ready"

====
