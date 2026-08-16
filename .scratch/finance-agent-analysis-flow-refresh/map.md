# Finance Agent Analysis Flow Refresh Map

This map is the shared context for the local issue tracker. Ticket 08 is the
review-remediation gate; its implementation is separate from the blocked UI
feature tickets and its independent acceptance remains with the coordinator.

## Ticket 01

`issues/01-fresh-session-state-and-cache-retirement.md` is resolved. Its Answer
covers fresh destination state, result-cache retirement, frozen follow-ups, and
generation invalidation.

## Ticket 02

`issues/02-nonblocking-kline-diagnostics.md` is resolved. Its Answer covers the
non-blocking quality diagnostics and the 20-bar model-routing boundary.

## Ticket 03

`issues/03-immersive-five-step-analysis-flow.md` is resolved. Its Answer covers
the immersive destination, five-step progress card, dynamic header, and stable
composer shell.

## Ticket 08

`issues/08-review-remediation-gate.md` is resolved. This gate repaired the Bridge
normalisation seam, typed progress details, status-tone semantics, cancellation
evidence, UI assertions, localisation coverage, and tracker context before the
downstream tickets proceed. The independent acceptance record and final gate
decision are recorded in the ticket Answer. A subsequent standards follow-up
moved page lifecycle ownership into Views, removed the retired result-cache
abstraction while retaining trace cleanup, and isolated K-line canonicalisation;
its independent acceptance is recorded alongside the original gate evidence.

## Downstream

Ticket 04 is resolved. Its Answer records independent acceptance of the
frozen-snapshot 3×3 summary and feature-tag presentation: focused unit coverage
and the iPhone Air UI persistence journey passed with 0 open findings.

Ticket 05 is resolved. Its Answer records independent acceptance of typed and
suggested follow-up message roles: 16 follow-up contracts and two iPhone Air UI
journey passes, with 0 open findings.

Ticket 06 is resolved. Its Answer records independent acceptance of retry and
Settings recovery: 79 targeted contracts and 15 relevant UI journeys passed,
with 0 open findings.

Ticket 07 is resolved. Its Answer records directional documentation/accessibility
acceptance and the final default offline Finance run: 294 total, 291 passed, 3
skipped, 0 failed; Live Provider was not included.

## Ticket 09

`issues/09-final-review-remediation-and-clean-release-gate.md` is resolved. Its
Answer records the final two-axis review and the clean-commit release evidence:
Bridge/View separation, complete English catalog coverage, agent numerics routed
through `Format`, removal of the No-Plan product surface production never emits,
typed tag colour semantics, recoverability-aware failures, real FinanceTests
membership for the deterministic-summary suite, and the reproducible
clean-worktree acceptance run from commit `e7018fc`: 342 total, 339 passed, 3
skipped, 0 failed, 0 expected failures on iPhone 17 Pro / iOS 26.5. The three
skips are the documented conditional ones; the iPad specialty passed 1/1 and the
Release cold-launch specialty is adjudicated against the same-machine baseline
per `docs/ACCEPTANCE.md:30` rather than by relaxing its threshold. Live Provider
was not run. Ticket 07's prior 294-test bundle remains historical evidence for
its dirty workspace; it is not the final clean-commit release proof.

Two P3 judgement findings were assessed and deliberately not actioned, with
rationale in the ticket Answer: the analysis/follow-up failure families stay
separate (their shared classification already lives in
`AgentBridgeFailureClassifier`, and merging would widen the follow-up contract),
and the oversized `FinanceAgentFollowUpCacheTests` split is deferred because it
would require the very `project.pbxproj` churn this ticket exists to avoid.

## Ticket 10

`issues/10-post-release-analysis-page-defects.md` is resolved. It fixes four
defects reported against the shipped analysis destination: the system tab bar
left drawn alone once `AppTabBar` is removed, the raw stage-2 JSON dumped into
the transcript, the unemphasised and uncoloured stage-1 diagnosis, and the
contentless program-rewrite rows. Its Answer records the two-step tab-bar
diagnosis — the first fix hid the system bar globally and broke two unrelated
root-page journeys, because that bar is what supplies each tab's bottom safe
area and blocks touches under the custom bar — and the clean-worktree
acceptance from commit `b858fdd`: 348 total, 345 passed, 3 skipped, 0 failed,
0 expected failures on iPhone 17 Pro / iOS 26.5, plus the iPad specialty 1/1.
