# Panel guide

Drag the header to move the panel or the corner to resize it. Minimize to show quick market buttons. `PanelTheme` changes the panel palette. The chart always uses Pandora.

Switching chart tabs or shrinking the window can temporarily move the panel to keep it visible. When space permits, the panel returns to the last position you chose. A drag changes only the coordinates you actually move.

Manager respects the chart's trade history, object descriptions and open trade levels. After a history refresh, Manager brings its controls back to the foreground without rebuilding a draft or interrupting a line drag.

Manager requests a 250 ms timer. If only a one-second timer is available, an alert, the trailing control and the title tooltip indicate slower updates. If both registrations fail, the panel and its automatic protection cannot start. Use the native MT5 controls to check positions and manage exposure.

## Reading the status row

If the status row is too narrow for the full message, Manager keeps the Guardian warning or the action alert visible. Hover over the row to see the combined message, including any pending reservation reference. **Nueva sin confirmar** means the replacement outcome is unknown. **Baja incierta** means cancellation could not be verified. **Nueva NO creada** means Manager did not create a replacement. Check the original order and broker history before acting again.

When the current Guardian version and the latest action cannot fit together, the row prioritizes the action. **Vigente** describes the current authorization. **Ultimo** introduces the most recent Guardian result, which may be a refusal even under an active grant. When space is tighter, only the last result appears with **ultimo**. Hover to check the full status before retrying. An accepted request with unverified protection still requires a broker check.

Manager keeps a six-point text minimum. The status and Journal rows use spare spacing to reserve 11 pixels each where possible. Pandora uses Arial below 13 pixels and restores its theme font when it fits again. On a very small chart, two projection captions can leave too little room even at this minimum. Enlarge the chart or hover over the message to check the details. In MetaTrader 5 build 6410 under Wine, the tooltip returned only the first 159 characters of a 177-character test message. The reference, action, ticket and result code precede the broker comment, which can be cut short.

## Prepare an order

- Click **Comprar** or **Vender** to prepare a draft. The selected side shows `*` and an active draft shows `X`. Click the same active button to discard the draft. Broker orders stay in place.
- Check the **Confirmar** label before submitting. If the license activates before the panel refreshes, the first click updates the confirmation. Review the draft and click again to submit.
- **Quick BUY/SELL** shows Ask for BUY and Bid for SELL at the symbol's precision. The price can change before execution. Each shortcut uses the configured stop distance, R:B and risk. It leaves the draft untouched. Check the side, size and protection before clicking.
- In **Individual**, a prepared order requires a verified selection with no matching position. Manager checks again after order preparation. Wait for unreadable holdings to recover before retrying.
- New panels default to 1% of balance per entry. Grupo adds no group risk or position cap. Broker volume and margin limits apply.

### Numeric fields

Enter a nonnegative decimal with a point or comma. Editable fields and the quick summary show the entered precision without rounding a lot to another tradable size. For example, on a 0.01 lot step, 0.015 remains visible and invalid. Enter 0.02 to correct it. An unchanged field preserves its value. A positive stop too small for the saved decimal format is rejected. Only an explicit zero requests no initial SL.

A rejected edit restores the last committed value and highlights the field border. Hover over the field to see the warning. Correcting it clears this warning without dismissing a broker alert or the last Guardian refusal.

Finish editing before acting. Until the edit completes, the preview, order size, partial close target and saved settings use the last committed values. Check the preview after editing and after restoring a chart.

### Visual Tester on build 6416

In one visual Strategy Tester run with Manager 0.20.2 (`9f1ec8e`), typing **0** and pressing Return left **Stop (puntos)** blank. The quick summary still showed **250**. A separate plain MT5 `OBJ_EDIT` field reproduced the symptom without Manager. With playback advancing, both **0** and **350** disappeared after Return or a click away. The timer and a working button still read **250**. The control reported no `CHARTEVENT_OBJECT_ENDEDIT` events.

This observation is specific to the tested environment. A blank field does not mean zero. Verify edits on an isolated native hedging demo chart with trading disabled for the EA instance. After finishing an edit, check the field, quick summary and draft preview. Reinitialize Manager on the same chart, account, symbol and Magic, then check the saved value. If the values disagree, stop before confirming or using Quick BUY/SELL. Keep license keys and other secrets out of Tester preset files.

### Broker checks

Manager checks Bid/Ask, stop distance and tick size during preparation, edits and confirmation. If the broker rules require a change to the locked stop, target or pending entry, review the adjusted levels and confirm again. A switch between Stop and Limit also requires confirmation. A moving market quote alone can change the estimated loss or calculated lot size without another click when the locked levels remain valid.

Quick orders adapt automatically and send once after `OrderCheck`. Money and percentage sizing use the effective stop. Fixed lots are preserved or rejected.

Pending edits, break-even and trailing respect freeze levels. Manager skips a change if it cannot verify the current protection or the level that must stay in place. A pending edit also requires a fresh check of the order, volume, protection, expiry and comment before modification or cancellation. Automatic adjustments never weaken existing protection. A rejected positive stop cannot silently become an unprotected order. Manager does not retry failed orders automatically. Check actual fills and protection at the broker. Acceptance alone cannot guarantee a fill or a loss amount.

If a request says **sin confirmar**, check orders, positions and broker history before acting again. During a Stop/Limit conversion the original order can be deleted while the replacement remains unconfirmed. Hover over the alert for details, including any pending Guardian reference.

**Parcial** on a market or pending entry, or **Reemplazo parcial** on a replacement, indicates a partial reply or evidence of a partial fill. A short deal alone cannot establish that the whole request executed. A market order can end with only the executed position. The panel omits the full request’s risk estimate for partial results.

A positive deal volume by itself cannot confirm a fill, even if it equals the requested size. A same-ticket edit with an unexplained deal volume also stays unverified. Check the fill and any remaining order. Manager verifies their SL and TP separately. For a new entry or replacement, both readings of each live order or position must match the requested protection. A verified result requires matching tickets, volumes and protection on both. The live position must agree with the reported entry after any verified reductions. An order’s nonzero position ID must match the fill. Multiple fills can leave protection unverified if the reported deal alone cannot establish the remaining volume. Missing or conflicting evidence leaves protection unverified. A known protection discrepancy on a matching order or position produces an alert even when the other evidence is uncertain. An unreadable level alone cannot establish that protection is missing. When the broker reports a deal, the position history must contain that same entry ticket, time and quantity, even after a complete exit. Manager leaves contradictory ticket associations provisional in Journal. For every replacement request sent after cancellation, the Experts log includes the original ticket and the order and deal IDs from the raw reply. A zero means the broker supplied no ID for that field. Verify any returned IDs against broker history before relying on them. There is no automatic retry.

For a new entry or replacement, Manager compares the order setup and any reported fill with the last broker quote second before sending. A missing or earlier timestamp leaves that association unverified. Manager compares the broker’s setup and fill timestamps in milliseconds. A fill cannot predate the setup of a matched order. An unreadable position reference cannot establish that an order is unfilled. Check the original ticket, broker history and the Experts log before acting again.

For a same-ticket edit, **parcial: orden modificada** confirms the new levels on the remaining order alone. Check any filled position separately. When the ticket changes during verification, confirm the new size and protection with the broker.

If price crosses the pending entry between the displayed confirmation and your click, check the new Stop or Limit label and confirm again. Converting an existing order requires broker history showing cancellation of the entire remaining volume. If that volume changed or cannot be verified, Manager stops after cancellation. Check fills and remaining exposure before preparing anything else.

### Orders without an initial stop

**Stop (puntos) = 0** removes the initial stop loss (SL). A fixed lot must be valid. Money or percentage sizing uses the broker minimum where allowed. There is no bounded loss estimate. Minimum volume does not cap losses.

Quick and R:B orders start without take profit (TP). Manual TP creates a draggable target. A pending draft starts one tick beyond the placement gap. Editing may be unavailable if the broker strips the original `Chu Sniper NS0` or `NS1` marker. Manual break-even and TP remain available. Adding a stop later cannot enable 1R trailing.

## Adjust open positions

Drag either projection line or its caption to preview the result. Releasing or canceling a drag changes no broker order. Only **Aplicar BE** or **Aplicar TP** requests the corresponding changes. Automatic trailing runs independently. Projections exclude unknown future costs and slippage.

**Alcance sin verificar** in the Apply tooltip means Manager cannot confirm which positions belong to the projection. The panel hides coverage counts and completion indicators, including while you drag. **Aplicar BE** remains available for verified stop improvements. TP waits for the full selection. If only opening costs are missing, you can still see how many positions already have the requested levels.

### Break-even (BE)

If only one side has eligible positions, BE selects it. Otherwise it uses the selected side. The draft keeps its own direction and prices. The preview shows estimated net P/L, balance percentage and retracement.

**Flotante sin verificar** means the selection’s net P/L is unknown. A single position with incomplete costs prevents a new BE estimate for the group. When the scope itself is uncertain, an existing manual BE can still tighten a verified position. A missing cost also hides projected net P/L, percentage and retracement while dragging a line or restoring a preview. An existing manual BE level remains available for protection. Check the price before applying it. When history reconciles, the panel calculates the estimates again.

**Solo mejoras de SL** means Apply can only tighten an existing stop or add a missing one. This restriction applies if the selection or a holding’s levels were unreadable in the preview or are unreadable on Apply. Wait for a complete preview before requesting an exact level that would loosen a stop.

On Apply, Bid must be strictly above the requested BE for BUY, or Ask strictly below it for SELL. Each ticket can receive the exact level or a broker-valid improvement. Frozen, rejected or unimproved stops stay unchanged. No change is queued for a later crossing.

If Guardian refuses a stop change, the status shows the covered tickets and the first reason. For example, **BE BUY 1/2 | Guardian: account_risk** means one of two tickets is covered. On a narrow row the count and reason may appear without the Guardian prefix. Check the tooltip for the number of refusals and review the remaining broker levels before acting again.

### Take profit

The TP preview starts at estimated BE for the selected positions, independently of existing targets. **Individual** requires a positive projected net result per ticket. **Grupo** includes losses and zeros in the total and requires both a positive total and a profitable executable subset.

Manager rechecks all selected positions and their opening charges and swaps before each request. The full total still includes holdings excluded from the executable subset. Both calculations use the same quote. An unreadable selection or a membership change stops the batch. When an earlier match or applied target freezes, is reached or needs a different price, Manager stops the batch. A reached target is rejected. A target still ahead but too close may move outward. Partial application is possible. Existing SL and pending orders stay unchanged. There is no rollback, automatic retry or compensating close. Check the panel counts and Experts log for each outcome.

### Read the display

Overlapping captions move apart or into temporary footer rows. Apply reflects current prices, existing levels and broker rules. Already matched levels generate no repeat request. The TP tooltip distinguishes covered tickets from valid participants. Estimated P/L uses effective targets, including valid matches and excluding frozen matches. Missing data can suppress the estimate.

### Check canceled previews

Run [Chu_Panel_Status_Tests](../Scripts/Chu_Panel_Status_Tests.mq5) on an unused chart with a valid quote and minimum lot on a connected, flat hedging demo with Journal off. The script checks canceled projections, numeric edits, interrupted saves, restoration, tab, footer and resize behavior, narrow titles, timer registration, license transitions, [Journal sender guidance](journal-connector.md#identify-the-sender) and synthetic broker response messages. It checks full and minimized quick quotes, tick updates and unavailable account identity. It uses temporary chart objects, prints the name of its isolated `SJ007_T02_Panel_*.txt` fixture and uses a separate `SJ007_T02_PanelGuard_*` folder for the synthetic Guardian marker. It sends no orders. Run once with each panel theme. Require zero failures per run. Verify the compiled storage profile, pending history, contact expiry, connection limit, pause and recovery guidance for license, archive and device refusals. Check an unidentified holding, an incomplete group and a verified group with unavailable opening costs.

The layout checks cover both message rows, Guardian and alert text, tooltips and drag targets with up to two projection captions below the panel. At six points, compare each narrow button with a taller reference on the same terminal. A font measurement alone can miss clipped pixels. Confirm actual quote visibility, drags, cancellations with positions, sender recovery and broker outcomes separately.

Run [Chu_Pending_Tests](../Scripts/Chu_Pending_Tests.mq5) under the same conditions with a point and tick size of 0.01. Leave the license key, Journal origin and pairing code blank. Its synthetic quotes and simulated order responses check reconfirmation, canceled volume, market replies, both sides of partial pending results, unavailable broker rules during verification, older replies, contradictory exits and fixed lot sizing. An unavailable account must block a quick entry and preserve the original pending order. Require zero failures. Verify the last valid online second and loss of permission before deletion, after deletion and during the final scope check. The script sends no orders.

For the [license window checks](licensing.md#verify-on-demo), read each simulated trace in order. **C** checks the request, **D** deletes #42, **H** reads cancellation history and **S** sends the replacement request. A successful response assigns #43. Compare the ticket states and warning before and after deletion. Keep this evidence separate from actual broker history in the [three connected demo sessions](ROADMAP.md#before-beta-and-deployment).

### Profit targets and closes

**Cerrar todo** asks for confirmation for four seconds. In **Individual** this covers only the highest eligible ticket. If the highest ticket is uncertain, Manager cancels the confirmation and reports **Cierre: alcance sin verificar**. In **Grupo** it covers the selected set. Conflicting ticket and position identifiers exclude both affected positions. You can still close or tighten stops on independently verified positions. If a target disappears, changes identity or leaves the scope, or another ticket joins the selection, Manager cancels the confirmation. Check the positions and start again. A confirmed close uses the remaining volume of each matching position. Manager skips tickets whose side or current volume it cannot verify.

**Realizar ganancia** counts all verified exit fills for the closing order, including fees and the share of entry costs. A receipt must identify a new closing order and new fills. Earlier exits on the same position do not count again, even in the same broker second. Manager pauses before the next position if a close is partial or cannot be verified. **Cerrar todo** still attempts the other eligible positions. If you see **neto sin confirmar**, inspect open volume and broker history before taking another action.

Before starting, Manager checks whether the planned lot sizes and known costs allow a positive net. **% flotante** needs verified costs for the entire selection. Before another request, Manager checks the outstanding holdings against the original target basis. Missing contributors or changed charges pause the target. **Dinero** can use a smaller set when it covers the amount. If actual proceeds fall short, Manager checks the next position’s identity, volume and opening costs again before requesting another close. Missing evidence pauses the target. If the target cannot be reached exactly, lot rounding may leave a positive result below the target. Check the actual net when you see **objetivo pendiente**. Prices and position eligibility may change during execution.

Opening volume must account for the remaining lots plus all exits, including close-by deals. A delayed opening fill can leave the costs unverified even when the visible entries equal the open lots. Wait for the history to reconcile before using a profit target. **Cerrar todo** remains available with a warning about the unconfirmed net.

Both **Aplicar TP** and **Realizar ganancia** require a positive estimated net result. A tiny remainder from floating-point rounding cannot turn a zero result into a profit. Allocated fees can include fractions of a cent, so a valid small profit can display as 0.00.

The profit target allows a difference of 0.005 in account currency. For example, a final gain of 0.25 fits a target of 0.245. A verified total of 0.03 already meets a target of 0.035. Manager applies the same rule before the first close and after each verified order.

Run [Chu_Exit_Tests](../Scripts/Chu_Exit_Tests.mq5) on an unused chart on a connected, flat hedging demo with Journal off, minimum lot 0.01 and step, tick and point 0.01. Require zero failures. Verify that a changed policy stops an unsent change and that tighter stops and reductions remain possible while online permission is unavailable. The script records simulated closes and protection changes, including recovered BE selections before and after a repaint, changed confirmation targets, shortfalls with missing or lost cost history, Guardian refusals on BUY and SELL, a tighter stop and closes without account identity, split fills, delayed entry costs, contradictory exit volume, fractional fees, repeated live tickets, identifiers and fills, corrected charges, winners freezing before or after a match or after application, zero-net plans, target boundaries and a rejected group contributor. It uses isolated `SJ007_T02_Stop_*` folders for the cancellation audit. Verify broker fills, costs and concurrent changes separately.

### Trailing at 1R

Activation and distance both equal the original SL gap for each position. Manager verifies weighted opening fills, entry `DEAL_SL`, `POSITION_IDENTIFIER`, opening order and volumes. Missing or conflicting history disables trailing for that position. The current SL cannot replace opening history.

Partial closes and manual BE preserve initial risk. Conflicting live identities pause trailing on the affected positions. A change in the position identifier or side resets the tracked price and retry delay for that ticket. Trailing tracks favorable quotes, respects cooldown and requires no BE crossing. Toggling it resets quote tracking. Restart reconstructs initial risk from history. The saved panel record contains only the ticket and its best price for each tracked position. Manager checks the current holding when restoring it, but cannot detect a change of identity under the same ticket while offline. Older presets cannot configure `ActivationPoints`, `TrailPoints` or `StepPoints`.

## Restore preferences

Keep the chart, profile and its file in the terminal's MQL5 Files sandbox. Settings are keyed by chart identity, account, symbol and magic number. Deleting the chart or file starts fresh. Strategy Tester skips restoration.

CSM170 stores independent BE and TP sides and prices, optional draft levels and favorable quote history. CSM140 and CSM160 upgrade on save. Older versions cannot read CSM170. Restoring settings never sends an order.
