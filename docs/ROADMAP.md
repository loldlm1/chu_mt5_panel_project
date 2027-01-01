# Manager and Journal QA handoff

**Manager 0.21.0 and Journal 0.7.0 · In progress.** [SJ-008](https://github.com/loldlm1/sniper_journal/issues/104) covers the compatible panel, online activation and five simultaneous connections per user. Follow [Journal draft #132](https://github.com/loldlm1/sniper_journal/pull/132) and the [joint verification ticket](https://github.com/loldlm1/sniper_journal/issues/115). The private loopback build ran on a flat hedging demo. Broker execution during an interruption remains **NOT RUN**. Only isolated hedging demos or Strategy Tester are eligible for verification.

## Previous campaign

[Manager 0.20.2 #59](https://github.com/loldlm1/chu_mt5_panel_project/pull/59) and [Journal 0.6.0 #103](https://github.com/loldlm1/sniper_journal/pull/103) closed [SJ-007](https://github.com/loldlm1/sniper_journal/issues/94). The owner amendment below applies only to that campaign.

**Owner amendment · 28 December 2026.** For loldlm1/sniper_journal#94 and its tickets, verify confirmed corrections with focused automated checks. Follow [AGENTS.md](../AGENTS.md) for independent Standards and Spec reviews and for deciding when corrections warrant a fresh pair. After resolving the findings and completing any required reassessment, run the full automated suite separately on the final integrated Journal and Manager revisions. Keep both PRs in draft until required checks pass and all actionable findings are resolved. Record failures and retests. Product behavior, protection, privacy and performance requirements still apply.

The owner removed further operational demonstrations and manual QA from this Story. No follow-up is required for browser campaigns, interactive or multi-terminal reruns, connected trades, Group Apply with an excluded holding or the three-mode timing exercise. An unperformed check remains **NOT RUN**.

## Native checks

Record both commit SHAs, working tree states, terminal and compiler builds, and source and EX5 digests. Follow the [local checks](../README.md#local-checks) and compare both v1 fixtures byte for byte with Journal. Compile the [EA](../Experts/Chu_Sniper_Manager.mq5) and all ten scripts with zero errors. Record every warning.

The original script checklist specified an isolated, connected hedging demo, a chart without an EA, Journal off and an empty inventory check first. Keep native evidence tied to its build. A skipped script remains **NOT RUN**.

| Set | Required scripts |
|---|---|
| Original five | [Inventory](../Scripts/Chu_Guardian_Inventory_Tests.mq5), [lease](../Scripts/Chu_Guardian_Lease_Tests.mq5), [rules](../Scripts/Chu_Guardian_Rules_Tests.mq5), [wire](../Scripts/Chu_Journal_Wire_Tests.mq5), [license](../Scripts/Chu_License_Tests.mq5) |
| Added five | [Expiry](../Scripts/Chu_Guardian_Expiry_Tests.mq5), [recovery](../Scripts/Chu_Guardian_Recovery_Tests.mq5), [panel](../Scripts/Chu_Panel_Status_Tests.mq5), [pending orders](../Scripts/Chu_Pending_Tests.mq5), [exits](../Scripts/Chu_Exit_Tests.mq5) |

Use the [license](licensing.md#verify-on-demo), [Guardian](guardian.md#verification), [connector](journal-connector.md#verification) and [panel](panel.md#check-canceled-previews) guides for prerequisites and expected results.

**SJ-008 · 1 January 2027.** Build 6410 compiled the standard and [loopback](journal-connector.md#private-loopback-build) EAs with zero errors and one Market version warning each. All ten scripts compiled without warnings and passed, including 62 license assertions. Use a chart with a fresh quote and bid above 200 points for the expiry fixture. The pending fixture needs a 0.01 tick and point, and the exits fixture needs 0.01 minimum lot and step. Keep the terminal free of modal dialogs while the panel script runs.

The downloaded private build reported contact, a checkpoint and a snapshot. A second chart stayed on standby. The panel showed a deliberate pause, the five-account limit, revocation and an unsupported build. Guardian blocked while authorization was unavailable and required a fresh grant after recovery. Four additional senders and the switching account were synthetic HTTP clients. The native scripts used paper positions and a recording adapter for stop improvements, reductions and closes. No broker orders were submitted. See the [joint evidence](https://github.com/loldlm1/sniper_journal/pull/132) for hashes, controls, failed attempts and remaining checks.

**PASS on Manager `132fc57`, build 6410.** The EA compiled with one Market version warning. All ten scripts compiled without warnings and passed, including all 62 license assertions. These checks cover controlled cases. Button, broker and reconnect observations are separate evidence.

**FAIL in visual Tester build 6416.** A typed stop disappeared while the previous value remained effective. See the [edit control comparison](panel.md#visual-tester-on-build-6416).

## Before beta and deployment

**Historical SJ-007 plan, superseded on 28 December.** The [Journal joint checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md#connected-demo-sessions) records the sessions at the revisions tested. Results apply only to those builds. Never test live.

- The three connected sessions covered manual capture first on C, import first on B and Guardian on A. The plan included multiple charts, account changes, pending replacements, partial closes, break-even, targets, trailing, restart and no-tick license expiry and renewal.
- The [controlled conversion checks](licensing.md#verify-on-demo) and deterministic broker replies are separate evidence. A voluntary partial close or simulated fill cannot establish a broker partial fill.
- The interruption plan distinguished controlled submission failures from actual outage, restart, reconnection and timing observations. It also specified a grouped change with independent verification of an excluded holding. That demonstration remained **NOT RUN**.
- The timing plan called for a comparison of sync off, active and recovering. Historical results cannot establish latency on later builds.

Private beta requires acceptance of the joint results. Deployment requires separate authorization.

## Earlier handoffs

**Partial.** Manager 0.20.1 and Journal 0.5.0 passed local checks. MetaEditor 6410 compiled the EA with zero errors and one Market version warning. One hedging demo account exercised the licensed order path. See the [handoff results](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#handoff-results), [SJ-006 checklist snapshot](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#sj-006--060) and [SJ-006 roadmap](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/ROADMAP.md).

Earlier implementation records cover the [connector](archive/SJ-004.md) and [Guardian](archive/SJ-005.md).
