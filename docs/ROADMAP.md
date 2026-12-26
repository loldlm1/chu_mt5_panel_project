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

1. Complete **ten sessions total across three isolated hedging demos**. Cover classic and protected modes, multiple charts, account changes, manual and quick entries, pending replacements, partial fills, break-even, targets, trailing and restart. Check license expiry without ticks and on each side of pending deletion. Never test live.
2. Interrupt API, broker and terminal operations before and after submission. Preserve uncertain reservations. Verify that reductions and exits remain available. Reconcile each account's orders, positions, fills, costs, P/L and Guardian events with Journal after each reconnect and session. Record remaining exposure at teardown.
3. Compare matched workloads with sync off, on and recovering. Record action latency, sync lag, queue drain, sample size and worst delays. Complete Journal's browser, HTTPS, Compose, upgrade, backup and isolated restore checks.
4. Record **PASS**, **FAIL** or **NOT RUN** per build, case and session with redacted evidence. Retest every fix and complete independent reviews on the same integrated revisions. Any required failure or missing result blocks readiness. Private beta requires acceptance of the joint results. Deployment requires separate authorization.

## Earlier handoffs

**Partial.** Manager 0.20.1 and Journal 0.5.0 passed local checks. MetaEditor 6410 compiled the EA with zero errors and one Market version warning. One hedging demo account exercised the licensed order path. See the [handoff results](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#handoff-results), [SJ-006 checklist snapshot](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#sj-006--060) and [SJ-006 roadmap](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/ROADMAP.md).

Earlier implementation records cover the [connector](archive/SJ-004.md) and [Guardian](archive/SJ-005.md).
