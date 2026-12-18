# Chu Sniper Manager (MQL5)

Expert Advisor for MetaTrader 5. The source-of-truth entry point is `Experts/Chu_Sniper_Manager.mq5`.

## Version

v0.20.1 (MQL5 `0.201`) targets Sniper Journal 0.5.0. It fixes flat-account inventory detection, lease identity checks and consumption timestamps. See [connector setup](docs/journal-connector.md) and [Guardian rules and recovery](docs/guardian.md).

**Predeployment QA is open.** MetaEditor build 6410 compiled the EA with zero errors and a Market version warning. One hedging demo account exercised the licensed order path. Before beta, complete the [joint MT5 checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md#controles-de-predespliegue) on the final revisions. It covers three accounts, ten sessions, the full panel, license transitions, restart, broker failures and sustained performance.

For history, see the [changelog](CHANGELOG.md) and archived implementation notes for [SJ-004](docs/archive/SJ-004.md) and [SJ-005](docs/archive/SJ-005.md). The initial commit preserves the original v0.12 logic in UTF-8.

## Build (MetaEditor)

Copy the contents of `Experts/` and `Scripts/` into the corresponding folders under an isolated demo terminal’s `MQL5/` directory. Preserve the relative header paths. Open `Chu_Sniper_Manager.mq5` in MetaEditor and press **F7**.

The equivalent command-line call in a configured Windows/MetaEditor environment is:

```text
MetaEditor64.exe /compile:"<full path>/Chu_Sniper_Manager.mq5" /log
```

Review the resulting compiler log. Only a real compiler invocation with 0 errors qualifies as compile-pass evidence. Use a demo hedging account or MT5 Strategy Tester for runtime checks; no live trading.

## Local checks

Run `python -m unittest discover -s tests -v` from the repository root for structural and shared contract checks. For the optional [license service](license-bot/README.md), run `python -m pytest -q` from `license-bot/` with test dependencies. Neither suite requires production credentials. The EA uses terminal inputs. The MCP client reads its own private environment.

## Panel preferences

`PanelTheme` selects the original or Pandora panel palette. Chart style always follows Pandora. Drag the header or resize corner; minimize to quick market buttons. Per-chart state is stored in the terminal's MQL5 Files sandbox and keyed by a hidden chart-profile identity, account, symbol and magic. Keep the chart/profile to restore state; deleting it or the state file starts fresh. Tester runs do not restore saved state. Quick BUY/SELL uses configured SL points, R:B and current risk; it does not send the prepared manual order. Demo and Real hedging are supported; netting and contest accounts are view-only. Fresh panels default to 1% of balance per new entry, and existing preferences are restored. Grupo imposes no artificial group risk or position ceiling; broker volume and margin limits still apply.

## Broker protection

At preparation/edit and explicit confirmation, new entry levels are validated against current Bid/Ask, stops level and tick size. A changed manual projection requires confirmation again; quick market entries adapt automatically and send once, after OrderCheck. Money/percent sizing is recalculated using the effective stop. Fixed lots are preserved or rejected. Existing pending modifications and BE/trailing respect freeze constraints; automatic adaptations never weaken existing protection. No unprotected fallback from a positive SL or automatic order retry. Explicit SL=0 is an intentional exception to protected entry, not a risk-limited order. Actual fills and losses can differ from estimates; accepted requests are not proof of a fill. All development/QA remains Demo/Tester only.

## Interactive BE preview

Break-even displays an estimated closing level for the selected side/scope. Drag the BE line freely and inspect the projected net P/L, balance percentage and retracement while moving it. Releasing or canceling a drag does not apply any BE-related broker modification. Only a separate deliberate click on `Aplicar BE` applies the current projection through the existing per-ticket broker-aware BE logic. The estimate is not a realized result or a guarantee that every position can accept the level. Automatic trailing, when enabled, continues independently and may change actual stops during preview. Demo and Real hedging compatibility is a continuing requirement; development verification remains Demo/Tester only.

On BE activation, a sole eligible direction is selected automatically; if both BUY and SELL are open, use the selected side. A prepared order keeps its own direction and prices; the BE side is labeled and persisted separately. CSM140 and CSM160 state is read and upgraded to CSM170 on save. At explicit Apply, each position requires its fresh executable quote to have strictly crossed the requested BE (Bid > BE for BUY, Ask < BE for SELL). Otherwise no stop modification is sent. After crossing, exact or existing broker-aware improving adaptation is allowed; frozen/rejected/no-improvement tickets retain their protection. No deferred execution. Automatic trailing does not use this crossing requirement.

## Drafts, independent TP, and initial-risk trailing

- **Draft controls:** click Comprar/Vender to prepare, click the same active button again to cancel only the draft. The selected side remains marked (*); an active draft shows X. Quick entries leave the draft untouched. Broker orders are never canceled by this toggle.
- **Management TP:** Activate TP independently of BE and the entry draft. The initial line starts at the scoped estimated BE, independent of existing targets. Both solid 3 px chart lines show their own live projection caption directly above the level when space permits (v0.16.0 BE presentation). Drag either line or its separate caption; overlapping captions use nearby nonoverlapping slots or panel fallback rows only when needed. The footer keeps its normal height when both captions fit outside, and grows by one row per actual in-panel caption without empty slots. Only `Aplicar TP` modifies executed positions' TP; it preserves each SL. Pending orders are untouched. Individual requires positive projected net P/L; Grupo requires a positive aggregate including individual losses and zeros. The projection includes all scoped positions and known costs, not just executable tickets. Before each send, revalidate the profitable executable subset and verified targets. Targets already reached are rejected; a still-ahead but too-close target may be adapted outward. Frozen, rejected or uncertain positions may cause partial application. Panel reports coverage/frozen/other counts, Experts log gives details; there is no atomic guarantee, rollback, automatic retry or compensating SL/close. BE remains independently available. All estimates exclude unknown future costs/slippage.
- **Trailing 1R:** Activation and distance equal the original effective opening SL gap for each position, derived from actual weighted opening fills and historical entry DEAL_SL tied to POSITION_IDENTIFIER. The terminal opening order and matching volumes are verified. Unknown/conflicting history and born-without-SL positions are skipped; never derive risk from today's SL. Partial closes and manual BE do not reset initial risk. Turning trailing off/on resets favorable quote tracking, not opening risk; restart reconstructs initial risk from history. A missing history record can disable trailing until reliable history becomes available. Existing monotonic broker-aware trailing and cooldown retained. ActivationPoints, TrailPoints and obsolete StepPoints inputs are removed; old presets cannot configure these distances.
- **Explicit no SL:** Stop (puntos)=0 means no initial SL. Fixed lot uses the specified valid lot; %/money uses broker minimum only if allowed, with no SL-based loss estimate. Quick and R:B draft entries have no initial TP; switching to manual TP creates a draggable valid target. Zero-SL pending draft starts at placement gap plus one tick. Positive stops retain protected sizing. No silent fallback. Pending edits retain optional levels only when original explicit no-SL marker (Chu Sniper NS0/NS1) confirms their intended absence; a broker that strips that marker may prevent editing such a pending order. Always inspect accepted protection verification. No-SL positions are never eligible for 1R trailing, even after adding a BE. Minimum lot is not a loss limit.
- **Persistence:** CSM170 retains independent BE/TP sides/prices, optional draft levels and existing favorable quote history. CSM140/160 readers migrate; older EA versions cannot read CSM170. No execution intent is persisted and no action on restore. Demo/Real hedging compatibility retained; development and QA Demo/Tester only.

### Projection presentation and live states

The BE and TP buttons share compact left columns. Apply derives its state from actual levels and fresh broker rules, not a remembered click: exact/applied, adapted, actionable, partial or unavailable. No repeated request for an already matched level. A quote or trailing change may make a valid change available again; only an explicit Apply executes. The two TP informational cells distinguish covered tickets from broker-valid participants (tooltip shows both) and estimate the net P/L of the valid subset at effective prices, including already-equal valid targets. Frozen exact coverage is not a new executable contribution. These are read-only snapshots, not guaranteed fills or profitability; fresh execution preflight remains authoritative. Unknown data suppresses the subset estimate. No new inputs or timer.


## Guardian

Optional per Journal account. Once synchronized as protected, new exposure uses a local policy gate, exclusive time-bounded authorization and durable reservations. Protective reductions and explicit closes remain available under existing broker/license constraints. No orders from the web and no automatic liquidation. See [Guardian](docs/guardian.md).

## Journal connector (SJ-004)

Optional account-wide, read-only reporting to Sniper Journal since 0.4.0, with pairing, durable outbox, broker history and explicit recovery. See [configuration and limitations](docs/journal-connector.md).

## Offline licensing (Story #44)

Owner: see [license bot setup](license-bot/README.md) and [CHU1 protocol](docs/licensing-crypto.md). The owner-authorized public key is already configured in `Experts/ChuSniper/LicensePublicKey.mqh`. Verify the exported public-key fingerprint matches the tracked include before compiling. For another signing identity, explicitly replace the include with its matching public export; existing licenses will not validate against a different key. Do not copy private.pem or .env into MT5. The public source can be modified to bypass checks; distribute the compiled EX5, not a purported tamper-proof verifier. Customer: paste the exact key in the EA input **License Key**; renew by updating that input and confirming. MT5 may retain input values in its normal presets/chart configuration; do not share these presets with others. The EA does not deliberately log the full license or add it to panel persistence.

Account ID range 1..9223372036854775807; universal accepts any otherwise permitted positive account. Days are positive integers up to floor((32535215999 - issueUTC)/86400), default 30; lifetime has no expiry. Temporal validity is UTC issued-inclusive / expiry-exclusive. Status labels: Licensed, License Required, Invalid License, License Key Setup Required, Account Mismatch, License Expired, License Not Yet Valid. Unlicensed EA stays attached, denies all new entries and pending edits/replacements, permits exits and existing protective management (no weakening SL). Previously placed pendings may still execute at the broker. A deliberate Stop/Limit conversion is not atomic: if validity is lost before the original pending is deleted, it stays untouched; if validity is lost after deletion but before recreation, the EA blocks the new send and reports an explicit partial-replacement alert. No automatic recreation, expiry-triggered cancellation or unauthorized new exposure. Account/symbol/magic/hedging gates remain. Universal keys can be shared and local clocks manipulated; no revocation service.

Native QA: compile the EA and `Scripts/Chu_License_Tests.mq5` together in MetaEditor (0 errors); execute the script and retain the complete PASS/FAIL summary (62 assertions, including adversarial RFC/test-only signed vectors). Test the two replacement expiry boundaries in Demo, including the original order state and the alert; the runner's pure policy checks do not simulate broker execution. Test only Demo hedging or Strategy Tester: valid/invalid/missing/expired/account-bound/universal/lifetime/renewal, account switch, expiry without ticks, manual/quick/pending entries, pending modifications/replacements, BE/TP/1R trailing/close/partial close, zero SL, magic/symbol restrictions, panel normal/minimized/BE/TP layout and persistence. No real trades. Validate installer/reinstall/fingerprint/permissions/crash/reboot/network recovery and actual Telegram owner-only issuance/copy on an authorized Ubuntu test host. Pending independent review.
