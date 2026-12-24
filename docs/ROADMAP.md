# Manager and Journal QA handoff

**Previous handoff · Partial.** Manager 0.20.1 and Journal 0.5.0 passed local checks. MetaEditor 6410 compiled the EA with zero errors and one Market version warning. One hedging demo account exercised the licensed order path. See the [handoff results](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#handoff-results).

**Current candidate · Journal 0.6.0.** Follow [SJ-006 PR #93](https://github.com/loldlm1/sniper_journal/pull/93) for review, visual QA and acceptance. The redesign covers Journal only. The [SJ-006 roadmap](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/ROADMAP.md) tracks the wider plan.

## Before beta and deployment

Use Journal's [joint checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md) at the revision under test. While #93 is in draft, see the [SJ-006 checklist snapshot](https://github.com/loldlm1/sniper_journal/blob/51e29eff71705994fc47c4b837b008e5a1f51deb/docs/QA-EXTERNAL.md#sj-006--060).

1. Record both final commit SHAs and working tree states. Compare shared fixtures, compile the EA and five test scripts, require zero errors and record native results.
2. Use three isolated hedging demo accounts over **ten sessions total**. Check the full panel, licensing, Guardian, broker failures, restart and performance. Reconcile history and P/L after each session. Use Strategy Tester for compatible cases only. Never test live.
3. Complete Journal's operational browser, Compose, HTTPS and backup/restore checks. Track **PASS**, **FAIL** or **NOT RUN** per case with redacted evidence. Retest fixes. Private beta requires acceptance of the joint results. Deployment requires separate authorization.

Earlier implementation records cover the [connector](archive/SJ-004.md) and [Guardian](archive/SJ-005.md).
