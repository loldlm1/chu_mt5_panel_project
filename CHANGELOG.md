# Changelog

All accepted updates are recorded here. Project versions use MAJOR.MINOR.PATCH, with one version per merged update. The MQL5 metadata encodes the minor and patch as three digits (e.g. v0.13.0 = 0.130). Intermediate QA commits are part of the same version.

## [0.21.0] — Unreleased

- Activate an approved Manager build against Journal 0.7.0 and verify the broker, server, login and currency before pairing.
- Resume interrupted pairing and protect the private queue across restarts. Show recovery guidance for unsupported builds, expired codes and license problems.
- Keep standalone licensing separate. With Journal enabled, increases require fresh online permission. Preserve stop improvements, reductions and closes.

## [0.20.2] — Unreleased

- Withhold BE and TP coverage when the selection is incomplete. A BE preview limited to stop improvements keeps that restriction through Apply, even if a missing reading recovers before the click.
- Cancel ambiguous Individual closes and skip conflicting holdings during protection. Reset trailing prices and retry delays when a ticket changes identity.
- Preserve one external observation per key while the Guardian queue is full. Keep the same warning for license expiry through the final replacement check.
- Require a complete live selection for Individual entry checks, grouped profit calculations, directional capacity and Guardian exposure. Keep verified tightening and explicit exits available.
- Recheck opening charges, swaps and membership between requests. Pause on conflicting receipts and withhold uncertain idea assignments.
- Verify that closed history can explain the saved stop-change volume. Report Guardian usage from the latest verified inventory.
- Recheck live identifiers and historical tickets in bounded pages before inferring closures or advancing Journal checkpoints.

- Require distinct broker tickets before using fills in recovery, profit, risk or trailing calculations. Keep Guardian’s first audit window through restarts.
- Recheck earlier TP matches and applied targets against the same executable quote as the next change. Stop the batch if a winner becomes ineligible.
- Skip unverified protection changes and retain explicit closes. Recheck pending orders before modifying or cancelling them. Require readable charges, size and direction for risk estimates.
- Match individual entry tickets and volumes before linking a deal. Preserve confirmed protection warnings when another property is unavailable.
- Record external stop violations only on evidence of a missing stop. Retry incomplete history before advancing Guardian’s cursor.
- Count only fresh closing orders and fills toward realized profit. Continue explicit closes with an unconfirmed net when history is unavailable. Skip holdings whose side cannot be verified.
- Use the same final broker quote second for protected entry receipts and recovery. Verify fill chronology in milliseconds and retain uncertainty on unreadable broker evidence.
- Mark floating and projected P/L unavailable when opening fees cannot be verified. Preserve manual stop adjustments and refresh estimates as history recovers.
- Reconcile opening fills, exits and live volume before trusting profit targets, risk, trailing history or a reported position size. Keep explicit closes available when costs are unknown.
- Leave a new entry or replacement unverified when its order or deal predates the attempt. Keep the original ticket association separate from the raw reply.
- Bind **Cerrar todo** to the selected positions. Require a new confirmation after the selection changes.
- Recheck opening costs before each profit-target close. Require verified costs for the whole selection when using a percentage.
- Log the original ticket and raw order and deal IDs for every attempted replacement after cancellation.
- Preserve reported deal volume through Guardian recovery. Wait for matching execution evidence before linking entries or confirming fills after interruption.
- Check the ordinary Guardian queue for missing events before sending or appending. Retain the acknowledged sequence and packet digest across restarts.
- Keep new Guardian entries and replacements unresolved when the broker order predates the reservation, even with an explicit ticket. Use the broker quote clock to avoid excluding a genuine fill on a fast host.
- Report partial market results independently of protection. Preserve a known SL/TP alert even if the other leg cannot be verified. For a same-ticket edit, distinguish an updated remainder from the filled position.
- Require entry deals to explain nonzero order position IDs. Recheck live and historical order evidence before linking tickets.
- Verify both the fill and remainder for partial pending entries and replacements. Check position IDs and live volume before linking classic tickets to a Journal idea and recover the actual replacement ticket from a matching deal.
- Retain the Guardian reservation when active order state, fill history or remaining volume disagree, including pending edits. Verify split fills by position and account for reductions and closures.
- Keep the latest Guardian refusal visible when a current grant and the prior result cannot fit together.
- Resume interrupted external observations under the original event ID. Stop recovery if an unacknowledged event is missing.
- Check the exact grant start before attributing a rule violation to an external deal in the same second.
- Keep delivering a full Guardian audit queue while preserving external observations and their original reasons. Block protected increases until the waiting batch can be recorded.
- Keep the first Guardian refusal on the BE status row alongside the number of covered tickets. The tooltip shows how many changes Guardian blocked. A rejected numeric edit highlights its own field and preserves the refusal through correction.
- Fit Guardian warnings and broker outcomes to narrow status rows. Use spare spacing around the status and Journal rows to prevent clipped text, switching to Arial when the Pandora font is too tall. Keep the full message and pending reservation reference in the tooltip, subject to the terminal's text limit.
- Preserve confirmed classic access when a healthy Journal sender shuts down. Record blocked requests against the verified local device when a refusal arrives before the lease loads.
- Require Journal-enabled charts to initialize idea storage before using a shared Guardian grant. Restrict the expiry script's file operations to a fresh test folder.
- Block new exposure if Manager cannot identify the account, even with Journal off. Keep in-flight reservations and audit records tied to their original account across sender and peer charts. Retry interrupted Guardian setup and preserve access refusals during recovery.
- Show Bid and Ask at the symbol's precision on both quick buttons. Show a repeated Guardian warning only once.
- Keep received Guardian denials effective across charts during lock contention. Explain account restoration separately from device replacement and retain queued audit evidence for verified recovery.
- Show which chart holds the Journal sender lock and how to recover if it closes. Keep device, storage and queue notices separate from Guardian and trade alerts.
- Sum split opening fees and verified closing fills consistently. Preserve the 0.005 target allowance when deciding whether to close the next lot.
- Block zero-net take-profit and profit-taking plans when floating-point rounding leaves a tiny positive remainder. Preserve positive fractional amounts after fee allocation.
- Remember the chosen panel position when switching chart tabs. Temporary size constraints and projection footers no longer overwrite untouched offsets.
- Keep the panel readable when trade history appears over it. Preserve chart preferences for trade history, open levels and object descriptions.
- Check that the selected lot steps can produce a profit before a target starts closing positions. Report unmet targets without changing the order of the positions.
- Require a visible matching confirmation when a license activates. Use the pending return filling policy on same-type edits.
- Recheck counterpart levels after slow preparation and revalidate ambiguous order references saved by older versions.
- Warn on the one-second timer fallback. If neither timer can start, stop before touching charts or preferences and direct the operator to native MT5 controls.
- Count all verified fills and costs for a grouped profit target. Pause on incomplete evidence while keeping explicit close-all actions available. Sum small fills with compensation so cumulative rounding does not block recovery.
- Remove extra separators on small charts to keep the license caption readable. The title tooltip repeats the full text.
- Keep unconfirmed stop retreats unresolved until the requested stop or closure is proven. Recheck full reservation references for entries without broker IDs and require consistent fill evidence before reconciliation.
- Require reconfirmation when the pending type changes and proof of unchanged canceled volume before replacing a pending order. Reject off-step fixed lots even near a valid step. Keep the license footer current across activation and expiry.
- Distinguish broker rejection from an unconfirmed entry, pending edit, deletion or replacement. Keep the alert visible when Guardian has a pending reservation and report lease or storage failures at the final check.
- Use only committed numeric edits for sizing, partial closes and recovery. Reject malformed saved amounts and positive stops that would reload as zero. Canceling one projection no longer labels the other as unapplied.
- Recheck the offline license immediately before submission, including after Guardian records its send intent. A pending replacement blocked after deletion reports that no new order was created. Existing protective reductions remain available.
- Add a [no-order expiry regression](Scripts/Chu_Guardian_Expiry_Tests.mq5) with an isolated clock and storage for the final license check.
- Check the lease and license against the same UTC second at each final submission decision.
- Keep chart levels behind panel labels so the active side, order type and sizing controls stay readable during a draft.
- Clear stale break-even and take-profit preview messages after cancellation, a scope change or the last eligible position closing. Preserve unrelated alerts.
- Show precise sizing inputs, stop distances, ratios and lot amounts. Correcting a rounded value now replaces the previous input, and input feedback no longer hides unresolved broker or Guardian alerts.
- Correct the chart title to show the current EA version. A structural test now checks the displayed version against the MQL5 metadata.

## [0.20.1] — Integrated 2026-12-18

- Recognize an empty, successfully read account inventory in Guardian. Previously, hashing a zero-length input failed on build 6410 and blocked a first protected entry. Existing positions, pending orders and unreadable inventory retain their checks.
- Match ASCII case differences in the broker and server labels returned by Journal. Keep exact checks on account, device, instance, login and currency.
- Retry the consumption sample after the grant issue second. A whole-second timestamp during that first second can precede the precise grant and leave the web display empty.
- Added read-only demo regressions for consecutive flat snapshots and lease identity mismatches. Remaining [predeployment checks](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md) are still open.

## [0.20.0] — Integrated 2026-12-17 (SJ-005, PR #58)

- Opt-in Guardian policy from Journal; account-bound lease, local risk evaluator and durable reservation before increased exposure, account-wide inventory, proof-based broker reference recovery, observed consumption and audit.
- Keep existing classic trade and licensing paths, protective reductions and explicit closes. Observe external activity without remote order execution or automatic liquidation.
- Guardian v1 fixture and static QA; native compilation and demo validation deferred to Codex by owner decision. See docs/guardian.md for limitations.

## [0.19.0] — Integrated 2026-12-17

- Opt-in Journal protocol v1 reporting for the whole account, including external activity; no web order execution.
- Persistent outbox, idempotent ACK, historical intervals, observations and recoverable error states; execution and licensing unchanged.
- SJ-004 / Journal PR #43 / Manager PR #53. Native MetaEditor and demo validation deferred to Codex after the roadmap, by owner decision.

## [0.18.0] — Unreleased

Story #44; tickets #45–#48. Candidate pending native MT5 and Ubuntu QA and independent review.
- Offline account-bound or universal Ed25519 licenses, default 30 days, custom days and lifetime.
- Private owner-only Telegram issuer with native copy button and Ubuntu 26.04 installer; stable key pair and non-root systemd runtime.
- One License Key input; cached signature and fresh account/UTC validation before new entries and pending edits, while retaining protective management and explicit exits.
- Review hardening: dedicated local service identity and ACL/path validation, clean isolated Ubuntu runtime with effective package verification, service-identity preflight, bounded per-update permanent delivery retries and default-duration validation; extended native adversarial runner.
- Review follow-up: reject stale service credentials and mounted runtime trees, validate effective transitive distro imports, stage the new venv before stopping the service, and preserve known HTTP error codes without treating truncated reads as permanent failures.
- Owner-authorized public key configured for distribution; an empty public key still fails closed. No DB, DLL, Docker, activation service or remote revocation.

## [0.17.0] — 2026-11-27

Story #34; PR #40; tickets #35–#39.
- Toggle manual entry drafts without changing broker orders or selected side.
- Simultaneous independently movable/applicable BE and TP projections; positive group net TP (including losing individual positions), per-ticket broker preflight, partial-result warning, preserve counterpart protection.
- Individual 1R trailing from verified original opening history, independent of later SL edits; remove fixed trailing inputs; unknown/zero opening SL excluded.
- Explicit zero-SL mode, fixed/minimum lot, no fabricated maximum risk, optional manual TP, preserved optional pending levels and verification.
- CSM170 migration from CSM140/160; removed input/preset and broker-comment limitations documented. Demo/Real hedging retained.
- QA amendment A (#41–#43): restore thick BE/TP chart overlays and live labels, nonoverlapping independent drag handles; compact TP row, read-only valid/covered counts and effective subset net P/L; broker-aware Apply states without duplicate sends. Same PR/version.
- QA footer fix: reserve space only for captions actually rendered in the panel; keep external overlays and compact fallback rows without blank gaps.
### Validation
- Owner accepted functional HEAD `8bf8f6c2ef5a50eb388ce270b8b8943bbe2825f5` on 2026-11-27 and explicitly authorized squash merge and story/ticket synchronization after the footer correction. Original PR acceptance checklist is marked complete by owner; later visual QA and readiness confirmed in chat.
- Initial integration: 32/32 focused structural checks and 59/59 translated decision scenarios across implementation revisions. QA amendment A: 29/29 structural and 23/23 translated decision scenarios, plus 7 synthetic geometry cases and 1 source assertion. Footer correction: 18/18 structural and 14/14 synthetic geometry scenarios.
- No raw MetaEditor compiler log, native RED/GREEN, independent native review, or CI check-runs supplied to this chat. Owner-reported acceptance is not independently reproduced compiler/runtime evidence. GitHub reports main unprotected, no reviews or unresolved threads, and no registered commit statuses/check-runs; detailed branch protection/rules endpoints unavailable. Owner accepted the current functional revision and authorized completion with these disclosed limitations.
- Final changelog-only closeout does not change executable code. No live-account verification, deployment or release performed.

## [0.16.0] — 2026-11-25

Story #30, PR #33; tickets #31–#32.
- Freely drag and release the BE projection without modifying broker stops; apply only through the existing Aplicar nivel button.
- Refresh estimated net closing P/L, balance percentage and retracement during dragging, using the existing UI cache and a bounded refresh.
- Keep existing broker-aware per-ticket BE application, independent trailing, pending-order behavior, saved preferences and Demo/Real hedging eligibility.
- BE selects the sole eligible side automatically (mixed sides respect selection), pins its direction independently of prepared orders, and preserves old state on migration to CSM160.
- Manual BE applies only after the executable quote strictly crosses the requested level, then retains broker-aware adaptation; otherwise preserves the existing stop. Automatic trailing unchanged.
### Validation
- Owner accepted functional HEAD `86863c14e9f07afa22ec5577195661d09c2ed99e` on 2026-11-25, marked all PR acceptance checks after reporting successful behavior and explicitly authorized squash merge and story synchronization.
- Initial revision: 23/23 focused static checks. QA amendment: 28/28 focused static checks and 24/24 deterministic scenarios using mechanically translated source functions in JavaScript with synthetic quotes/positions, not native MQL5 execution.
- No independent native reviewer, MetaEditor invocation, raw compiler log or broker verification by this chat. Owner QA is reported acceptance; development verification remains Demo/Tester only.
- Final changelog-only closeout does not alter executable code. CSM160 reads legacy CSM140 state; older versions cannot read the new state format.

## [0.15.0] — 2026-11-24

Story #22, PR #29; tickets #23–#28.
- Shared broker-aware order preparation, safe tick-grid alignment and adaptive SL/TP.
- Protected manual and quick entries with effective-stop sizing and OrderCheck; no unprotected fallback.
- Freeze-aware pending edits, per-ticket adaptive BE and monotonic trailing.
- Demo/Real hedging support, account mode in the header, fresh risk default 1% per entry, no artificial group cap.
### Validation
- Owner accepted functional HEAD `72ea954d4f9334d5f60fade6eb712089ed90e21a` on 2026-11-24, marked all PR acceptance checks and reported successful behavior in Demo and a personally conducted minimum-lot LIVE/REAL QA. The owner expressly authorized squash merge. The live test is owner-reported, not independently verified; no live trade was performed by this workflow.
- Direct source review: 39/39 static checks and 20/20 arithmetic cases using mechanically translated pure functions in JavaScript, not native MQL5 execution. No independent native agent review, MetaEditor invocation or broker test by this chat; raw compiler log not received.
- Final changelog-only closeout does not alter executable code. Broker conditions, slippage and gaps remain variable; successful QA does not guarantee all future executions.

## [0.14.0] — 2026-11-24

Story #14, PR #21; tickets #15–#20.
- Exact Pandora chart style and independent Original/Pandora panel themes.
- Movable, resizable and compact panel with persistent visual and operational state.
- Market quick BUY/SELL using shared risk sizing and configured SL/R:B; Grupo default.
- Larger quick BUY/SELL buttons (50 px base height), compact two-decimal presentation without reducing execution precision, and resize grip integrated into the status row.
- Fix stale chart object caches on timeframe changes; restore scoped visual and operational preferences.

### Validation
- Owner accepted functional HEAD `21b38179d06dc42e68ef571928e1dc1ef7e8ce9a` after reporting successful testing and checking all MetaEditor/Demo acceptance items in PR #21 on 2026-11-24. No additional bugs reported.
- Direct source review: 40/40 initial static checks and 26/26 focused amendment checks on their respective revisions. No independent native agent, MetaEditor invocation, or broker test run by this chat.
- Final changelog-only closeout does not alter executable code.

## [0.13.0] — 2026-11-24

Story [#7](https://github.com/loldlm1/chu_mt5_panel_project/issues/7), PR [#13](https://github.com/loldlm1/chu_mt5_panel_project/pull/13), tickets #8–#12.

### Added / improved
- Thick, single-click draggable order preparation levels; market orders show only SL and TP.
- Stable manual SL/TP prices and pending entry editing that preserves relative SL/TP distances.
- Broker-backed pending order modification and prevalidated Stop/Limit replacement; explicit error handling for non-atomic cancellation/recreation.
- Simple trailing per position with common activation and distance; protection never weakens automatically.
- Adjustable BE in Individual/Grupo with estimated close P/L and explicit manual SL movement in either valid direction.
- Grupo allows additional entries without a separate averaging toggle.
- Panel controls take priority over overlapping lines, with reduced redraws and UI-only fee-history caching.

### Validation
- Owner accepted functional HEAD `94091a3ac70b3bb76b97bfb2a18ac2aad32862be` following MetaEditor and Demo QA (all PR acceptance checks marked).
- The final version change is metadata/documentation only; no executable trading change.

## [0.12.0] — 2026-11-23

Historical baseline (original EA metadata `0.12`), story #1, [PR #6](https://github.com/loldlm1/chu_mt5_panel_project/pull/6).
- Modularized the original EA into six MQL5 headers without intentional trading behavior changes.
- Owner confirmed compilation and Demo startup/operation; existing Market version-format warning recorded.
- Added project conventions for Matt's workflow.

