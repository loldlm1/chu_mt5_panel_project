# Offline licensing

These keys work with Journal disabled. With `JournalEnabled=true`, use
[online activation](journal-connector.md#setup). Manager checks the online
account independently and never falls back to the standalone key.

## Activate or renew

Paste the exact key into **License Key** and confirm. Repeat with the replacement key to renew. Keep presets and chart settings private. MT5 may retain input values. The EA does not deliberately log the full key or save it in panel state.

Check the panel for **Licensed**. For **License Required**, **Invalid License** or **Account Mismatch**, check the key and account. For **License Not Yet Valid** or **License Expired**, check UTC time and validity. **License Key Setup Required** calls for an owner check of the public key.

## When a license is invalid

The EA stays attached. New entries, pending edits and replacements are blocked. Exits and protective management remain available without weakening SL. Existing pending orders can still execute. Account, symbol, magic and hedging checks still apply.

Stop/Limit conversion takes two steps. If validity ends before deletion, the original stays in place. If it ends after deletion, Manager blocks resubmission and reports a partial replacement. Inspect the broker state. Manager never recreates the order automatically.

## Owner setup

Follow the [license bot guide](../license-bot/README.md). Before compiling, compare the exported public fingerprint with [LicensePublicKey.mqh](../Experts/ChuSniper/LicensePublicKey.mqh). Changing the signing identity invalidates existing keys. Keep `private.pem` and `.env` out of MT5. Distribute the compiled EX5. Source checks can be modified.

The [CHU1 contract](licensing-crypto.md) defines account limits and UTC validity. The default term is 30 days. Lifetime licenses never expire. Universal keys are transferable. Local clocks can be altered and offline licenses have no revocation service.

## Verify on demo

Independent review of the verifier and order paths is required. Keep its evidence separate from script results.

1. Compile the EA and [license tests](../Scripts/Chu_License_Tests.mq5) in MetaEditor with zero errors. Run the script and retain the full result for all 62 assertions.
2. Check missing, invalid, future, expired, mismatched, account-bound, universal and lifetime keys. Include account switching and observe one actual expiry without ticks and renewal on the unmodified demo EA.
3. Run the [pending script](panel.md#check-canceled-previews) with its synthetic clock and broker. Check the calls, ticket state and exact message. Before issuance the original stays intact. At issuance and in the last valid second, one replacement succeeds. Expiry before deletion leaves #42 intact and reports **License Expired**. Expiry after deletion, including during reconciliation or the final scope check, leaves both tickets absent and reports **ALERTA: #42 eliminada; licencia no valida; nueva NO creada**. Neither expiry case may submit a replacement.
4. Follow the [joint QA handoff](ROADMAP.md) for three connected demo sessions. Keep simulated results separate from observed executions. Include manual, quick and pending orders, partial closes, BE, TP, trailing, zero SL, symbol and magic filters, minimized layout and persistence. Verify any service rollout separately on an authorized test host using the bot guide.

### Check expiry during a submission

Compile [Chu_Guardian_Expiry_Tests](../Scripts/Chu_Guardian_Expiry_Tests.mq5) and run it on a separate chart without an EA on a connected, flat hedging demo. Use a symbol with a valid quote and a minimum lot. Require zero failures. Verify refusal of a mismatched idea before send intent, loss and renewal of online authority, refusal on peer charts, earlier same-origin device evidence and recovery of queued work. Check that the script created a fresh folder and reported that all native file operations stayed inside it. A skip leaves this check open. Simulated storage and account identity failures can log pending audit discrepancies.

The script calls the submission gate without sending any order. It uses synthetic license claims in its own memory. Its test clock advances to expiry when the first Guardian audit event reaches disk. Each run prints the unique `SJ007_T02_Expiry_*` folder it creates under the terminal's MQL5 Files sandbox. Keep that folder for diagnosis or remove just that run's fixtures after review. The script does not change the terminal clock or the EA's license. Check real pending replacements and broker outcomes separately.

The script uses a 16-slot audit queue to test the full-capacity transition and recovery in its private folder. It interrupts event storage before the observation marker is saved, checks that a retry keeps the original event ID and verifies that a missing unacknowledged event stops delivery. The EA uses 4,096 slots.

The same script checks authorization refusals, a competing lock handle,
missing account details, changes of identity before and after a send
intent, interrupted origin lookup and device recovery using simulated
HTTP responses. It covers shutdown after a healthy classic response,
restoration or a refusal, including the audit for a blocked entry.
It checks a secondary chart with incomplete Journal
startup against one that can record order mappings. Verify real
concurrent charts, archive and restore, and revocation separately.
