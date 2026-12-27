# Manager and Journal QA handoff

**Manager 0.20.2 · Joint QA open.** Follow [Journal SJ-007 #94](https://github.com/loldlm1/sniper_journal/issues/94) for the acceptance criteria, [Journal T02 #96](https://github.com/loldlm1/sniper_journal/issues/96) for the Manager panel checklist and [Journal draft PR #103](https://github.com/loldlm1/sniper_journal/pull/103) for integration progress. The Journal 0.6.0 redesign merged in [Journal PR #93](https://github.com/loldlm1/sniper_journal/pull/93).

## Native checks

Record both commit SHAs, working tree states, terminal and compiler builds, and source and EX5 digests. Follow the [local checks](../README.md#local-checks) and compare both v1 fixtures byte for byte with Journal. Compile the [EA](../Experts/Chu_Sniper_Manager.mq5) and all ten scripts with zero errors. Record every warning.

Choose a chart without an EA on an isolated, connected hedging demo with Journal off. Verify empty inventory first. Run the five original checks and the five added in 0.20.2. A skipped script remains **NOT RUN**.

| Set | Required scripts |
|---|---|
| Original five | [Inventory](../Scripts/Chu_Guardian_Inventory_Tests.mq5), [lease](../Scripts/Chu_Guardian_Lease_Tests.mq5), [rules](../Scripts/Chu_Guardian_Rules_Tests.mq5), [wire](../Scripts/Chu_Journal_Wire_Tests.mq5), [license](../Scripts/Chu_License_Tests.mq5) |
| Added five | [Expiry](../Scripts/Chu_Guardian_Expiry_Tests.mq5), [recovery](../Scripts/Chu_Guardian_Recovery_Tests.mq5), [panel](../Scripts/Chu_Panel_Status_Tests.mq5), [pending orders](../Scripts/Chu_Pending_Tests.mq5), [exits](../Scripts/Chu_Exit_Tests.mq5) |

Use the [license](licensing.md#verify-on-demo), [Guardian](guardian.md#verification), [connector](journal-connector.md#verification) and [panel](panel.md#check-canceled-previews) guides for prerequisites and expected results.

**PASS on Manager `132fc57`, build 6410.** The EA compiled with one Market version warning. All ten scripts compiled without warnings and passed, including all 62 license assertions. These checks cover controlled cases. Record actual button, broker and reconnect outcomes separately.

**FAIL in visual Tester build 6416.** A typed stop disappeared while the previous value remained effective. See the [edit control comparison](panel.md#visual-tester-on-build-6416). Use a native demo chart to verify input acceptance.

## Before beta and deployment

**NOT RUN on the final integrated pair.** The following checks remain open. Use the [Journal joint checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md) at the revisions under test. Keep earlier isolated demo results tied to the builds that produced them. Use Strategy Tester only for compatible cases. Verify actual fills and broker responses on demo.

1. Complete **three linked sessions, one on each isolated hedging demo**. Use the actual Manager panel connected to the local HTTPS Journal. Open, manage and close a real demo position in each session. Verify actual fills, costs and results independently against Journal. Never test live.
   - **01 · C, manual first.** Publish a planned idea, use the classic panel with protection and reconcile its executions and notes.
   - **02 · B, import first.** Compare the chart quote with Market Watch and tick history for the same broker symbol before trading. Check quick and pending workflows. Import before matching manually, count each fill once and confirm separation from C.
   - **03 · A, Guardian.** Confirm the effective policy and grant. Show an unsafe increase being refused while a permitted protected position remains manageable. Reconcile Guardian history and the final balance.
   - Across the three sessions cover multiple charts, account changes, pending replacements, partial closes, break-even, targets, trailing and restart. Observe one actual no-tick license expiry and renewal on the unmodified EA.
   - Record the [controlled conversion checks](licensing.md#verify-on-demo) separately. Use deterministic responses for rare cases such as broker partial fills, ambiguous replies and truncated references. A voluntary partial close or simulated fill cannot establish an actual broker partial fill.
2. Use controlled API, broker and terminal interruptions immediately before and after submission. Preserve uncertain reservations, prevent duplicate requests and verify that reductions and exits remain available. Separately verify an actual API outage and recovery, a terminal restart, a broker disconnection and reconnection, and protection timing while flat. Keep controlled and observed results separate. Reuse only verified, unchanged evidence. In a stable demo window, use **Grupo** to apply a change to the intended positions together. Independently check the broker results and confirm that an excluded holding stays unchanged. Reconcile each account's orders, positions, fills, costs, P/L and Guardian events with Journal after each reconnect and session. Record remaining exposure at teardown.
3. Compare matched workloads with sync off, on and recovering. Record action latency, sync lag, queue drain, sample size and worst delays. Complete Journal's browser, HTTPS, Compose, upgrade, backup and isolated restore checks.
4. Record **PASS**, **FAIL** or **NOT RUN** per build, case and session with redacted evidence. Retest every fix and complete independent reviews on the same integrated revisions. Any required failure or missing result blocks readiness. Private beta requires acceptance of the joint results. Deployment requires separate authorization.

## Earlier handoffs

**Partial.** Manager 0.20.1 and Journal 0.5.0 passed local checks. MetaEditor 6410 compiled the EA with zero errors and one Market version warning. One hedging demo account exercised the licensed order path. See the [handoff results](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#handoff-results), [SJ-006 checklist snapshot](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#sj-006--060) and [SJ-006 roadmap](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/ROADMAP.md).

Earlier implementation records cover the [connector](archive/SJ-004.md) and [Guardian](archive/SJ-005.md).
