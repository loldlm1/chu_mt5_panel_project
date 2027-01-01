# Guardian — SJ-005

Guardian is optional per paired Journal account. After protected synchronization, local exposure-increasing actions require valid identity, current policy, exclusive authorization (at most 900 seconds, shorter at boundaries), reliable facts, valid stop and a durable reservation. The Manager still makes only user-directed trades. Existing license and broker gates remain; explicit reductions/closures do not require new risk capacity. Confirmed classic/unlinked accounts retain baseline execution; a linked account without a confirmed configuration fails closed for new exposure. A newly enabled policy is only known after synchronization. No HTTP in order or trade callback; periodic connector timer handles leases, recovery and audit.

Modules: `GuardianRules` pure evaluation; `GuardianLease` and `GuardianClient` parse, persist and refresh identity-bound authorization; `GuardianFacts` account inventory/history and rule observations; `GuardianOrders` serialized reservation, pre-send revalidation and reconciliation; `GuardianAudit` durable event queue and external observation. The common gate covers market/pending entries, replacement and risk-increasing modifications. No automatic liquidation or cancellation of external orders. An explicit baseline pending replacement can cancel its original order before sending the replacement. Whole-account inventory includes external positions and pending orders. Unknown SL, costs, grouping, broker time or required reference/history block the relevant decision. Equity at an exact historical boundary may be unavailable; do not substitute a guessed balance. Broker slippage/fees cannot be guaranteed.

One unresolved local reservation per account is deliberately conservative. New reservations persist a prepared state, then a durable send intent before calling the broker. After a crash, a prepared record is provably unsent; an uncertain send is not a rejection. A protected market/pending entry (including replacement) uses a `CSG-` + 26 hex reservation reference in the broker comment, leaving classic comments unchanged. The full reference is logged and shown for a pending reservation. A missing response ID is recoverable only if exactly one tagged broker order with matching identity, type, volume and time is found, then its full fill and remaining volume/position protection or closure are proven. Repeated tickets in a history selection cannot prove closure, volume or historical usage. Modification recovery uses exact order/position identity and current protection or terminal history. If the broker truncates/removes the comment, history is unavailable, or no conclusive evidence exists, keep blocked; inspect the exact broker history/Experts log and contact broker support. Never clear files or match similar orders to bypass uncertainty. Server-known unresolved reservations prevent transfer; server cannot see old unsent local files. Exclusive leases are not global locks at the broker.

Manager stages each external observation and its identifying key together in a checksummed waiting record for that account and device. After an interruption it can finish saving the observation under the same event ID. Manager checks the ordinary queue against the saved event sequence before appending or delivering. A missing middle or tail event stops delivery and protected increases. A checksummed local acknowledgment record also detects lost heads once a queue has been anchored. If interrupted after saving the acknowledgment, Manager can replay the same immutable head. It rejects a different payload under that ID.

Older queues may have a previously acknowledged prefix and no acknowledgment record. Manager checks the surviving events as a continuous suffix ending at the saved sequence. An absent prefix or a completely empty older queue alone cannot establish what was delivered. A damaged restore can lose evidence beyond local detection. Preserve the sequence, acknowledgment record, queue, waiting record and markers together. If **Journal: auditoria incompleta** appears, preserve the files and reconcile with server history before resuming.

If all 4,096 audit slots are occupied, the waiting record can hold the current observation pass, up to 32 events. An order can disappear before the next timer. The record preserves each observed ticket, time, policy and reason. A repeated observation key keeps its first event and uses one slot. A missing stop on the same order has its own key. Further observation scans and protected increases wait. A matching acknowledgment releases one slot at a time for the original events. Manager retries the history window after recovery. Activity never observed during an outage cannot be reconstructed from this record alone.

An observed external position or pending order can be recorded even when the stop cannot be read. A stop violation requires a verified zero. Manager saves the first history window’s lower bound before scanning. An unavailable deal property needed to classify an entry leaves the history cursor in place for another scan, even after a restart.

Other EAs, manual trades or local tampering are outside preventive control. Direct external entry violations (SL, symbol, window, lotage) are attributed only with broker evidence and confirmed UTC inside the exact known grant; aggregate numeric breaches are separate observations, not blame. Historic rules and missing groups/fees/equity are not guessed. Periodic account consumption is published only as a grant-bound observation, with unknown metrics and no double-counting an unresolved reservation. Journal considers data older than 120 seconds unknown; authorization alone is not protection certification. Audit failures fail conservatively: per-chart bounded deferred queue retries blocked attempts and discrepancies with original timestamp and identity, plus Experts log; physical disk loss, crash or overflow cannot guarantee durable recording. Corrupt persistent state must be preserved and investigated, not reset to grant new exposure. A server policy change becomes effective locally after synchronization; unlinked/classic installations cannot be remotely forced to enforce it.

For entries in the second a grant starts, Manager checks the precise UTC issue time against the broker timestamp. A grant issued at 12:00:00.500001 first qualifies a deal at 12:00:00.501. If the exact issue time is missing or inconsistent, Manager still records the manual activity but skips assigning a rule violation during that second. The expiry second stays excluded. Authorization and heartbeat timeouts are unchanged.

Guardian checks each live position ticket and stable identifier once per position, and each pending ticket once per order. Ambiguous or unreadable inventory blocks increases and leaves observed totals unknown. The final group check must still support the reserved idea. Consumption and excess reports use the same verified charges, swaps and quotes.

After an uncertain manual stop retreat, a stronger stop can still be the original one. Guardian waits for the requested level on the same position or proof of its closure. If the level changes again before confirmation, the reservation can remain unresolved. A balanced history can prove closure only if the open volume reached at least the saved size. Older partial exits can make the original opening volume larger. Never move a stop to force reconciliation. Entry recovery still accepts tighter protection.

For a new entry or replacement, the broker order must have been set up in the reservation start second or later, even with an explicit order or deal ID. Manager uses the last broker quote time, since the local server-time estimate can run ahead of execution. A missing quote time, or one outside the same ten-second freshness window used for Guardian quotes, blocks a new protected entry. Immediately before sending, Manager checks the last quote again, including after cancellation of the original order. If the second advanced, Manager saves the new lower bound and rechecks authorization. A further change during that write stops the unsent attempt. The immediate receipt and recovery use the same saved second. A missing reservation start time leaves the reservation open. An edit can target an existing older order.

Order setup and deal times must also agree at millisecond precision. Every matched fill must be at or after setup. An unreadable order property, including a failed position ID read, leaves the reservation unresolved. A verified zero position ID can support an unfilled order when the remaining volume and deal history agree.

Even a positive acknowledgment can lack both ticket IDs. Guardian then checks the full reference again before mapping an entry and after any incomplete attempt. A partial response or a live partial order needs actual fill evidence and matching remaining volume. Guardian checks the active or historical order again after reading fill history, including when recovering a pending edit. Missing history, ambiguous references or conflicting IDs leave the reservation open.

A reported deal volume needs a matching entry deal, including when the amount equals the entire request and no deal ID was returned. If a deal ID was returned, its own volume must match. A single full deal cannot explain a partial reply. Later split fills can complete the order. For an edit, only a fill following the reserved remainder can explain a new execution. A rejected or ambiguous reply that includes a deal volume cannot prove rejection.

A successful placement with a zero reported volume and matching unfilled order can resolve. A lost reply, an interruption before the response reaches disk, or an older reservation without a recorded reply volume leaves an active unfilled order unresolved. Guardian waits for verified execution or conclusive terminal history. An independently proved cancellation or expiry with no fills can resolve an absent reply. It cannot resolve a conflicting positive fill claim. Invalid amounts remain unresolved. Never edit a record or submit another request to force recovery.

When an order reports a position ID, Guardian requires a matching entry deal before mapping or reconciliation. A full remaining volume and a live position with the same ID cannot establish that link on their own. It compares the individual entry tickets, times, symbols, magic numbers and volumes in the order and position histories before writing any idea mapping. Matching totals alone cannot reconcile a different ticket or a changed split. Even an exact live match requires consistent entry and exit history. A larger live volume is inconsistent. A smaller one requires exit history that explains the difference. Guardian allocates only opening charges to the remaining volume. Credits may improve the panel’s net profit but do not reduce Guardian risk. A closed position requires proof of the complete exit.

Older versions could save an inferred order ID before confirming the fills. For an uncertain record with only an order ID, Guardian requires a unique full reference matching that exact order. An ambiguous legacy record stays unresolved. During a protected stop change, a concurrent change to either level cancels the unsent request if detected at final verification.

## Identity and inventory

On Manager 0.21.0, Journal activation and a fresh heartbeat precede
Guardian network requests. Online permission and Guardian authorization
expire independently. Build and license refusals retain queued evidence
and block increases. A fresh matching policy response is still required
to clear a refusal. See [online permission](journal-connector.md#online-permission).


Check the Journal contact and Guardian messages separately. A sender or
peer can report contact while Guardian is still blocked. After contact
expires, a refusal, or a sender restart, wait for a new policy reply for
this account, device, instance, sequence and connection. The sender
checks the [connection revision](https://github.com/loldlm1/sniper_journal/blob/main/docs/GUARDIAN-PROTOCOL.md#connection-changes)
and shares the confirmed sequence only in temporary terminal memory.
A continuing heartbeat preserves a valid confirmation. A new admission
cannot revive either a protected lease or a cached classic configuration.

During a pending replacement, loss of authority before deletion preserves
the original order. After deletion, Manager can stop the replacement but
cannot restore the deleted order. Check the broker's orders and history
before trying again. Reconcile unresolved reservations and keep all queued
audit files. A license renewal or a heartbeat alone cannot release a hold.

A healthy sender keeps the account's confirmed classic mode when you
turn off Journal. A real refusal still blocks increases after shutdown.
If an entry is blocked before the lease loads, Manager checks for a
verified local device before recording the event. An unreadable device
identity cannot be used to assign an audit event.

A received access denial blocks new exposure across the account's charts
even if another chart is using the Guardian mutex. See [sender recovery](journal-connector.md#identify-the-sender)
for archived accounts and revoked devices. A fresh authorized response is
required after a denial. Protective reductions and explicit closes remain
available subject to the usual broker and permission checks.

If Manager cannot identify the account, **Guardian: bloqueado** appears
even with Journal off. New exposure must wait until Manager can check the
account's own records. The company, server, currency and login must all
be available. After an account change, let the chart reinitialize before
increasing exposure. Guarded increases on both sender and secondary
charts stay bound to the original account. Protective reductions and
explicit closes do not depend on Guardian availability. An interruption
after a send intent can leave the reservation unresolved. Verify the
original account and broker history before retrying. Keep the reservation
for reconciliation.

Each chart with Journal enabled must identify the account's shared
folder for linking orders to ideas, even when another chart sends the
reports.
If account details were missing when Journal started, wait for the
correct account to synchronize. Verify the account and origin, then
reinitialize Manager on the affected chart in F7. Keep the pairing
code empty for an existing device. Check the Journal and Guardian
messages again before increasing exposure.

If the sender acquires its Journal lock but Guardian cannot identify the
account during startup, the timer retries setup for that account. A
missing origin identifier cannot confirm a protected lease. If the
refusal cannot be recorded, preserve the files and follow the storage
recovery steps below.

After pairing or changing devices, wait for the first policy confirmation.
If the mode record is missing but prior authorization or binding evidence
survives, treat the account as unconfirmed. Restore and reconcile the
complete profile. A genuinely unused account with only an initial invalid
lease stays unlinked. For older profiles, even a chart with reporting off
can detect that device state exists for its exact account and configured
origin. This includes earlier HTTPS deployments, even when the current build
cannot send to that address. The local check tests for the state file or
its interrupted publication without opening credentials. It does not search
other origins. For a continuing deployment follow the
[original-service upgrade steps](journal-connector.md#continuing-an-earlier-https-deployment). Manager cannot detect a lost link
if every local record has been removed.

If the sender cannot persist the denial, it blocks locally and tries to
hold the existing mode or startup lease against new readers until storage recovers.
Another chart cannot rely on that signal if the terminal can neither write
nor lock the record, or the process exits before recovery. A request past
its final check cannot be recalled. On storage errors, stop new exposure on
every chart and verify the account and authorization before resuming.

Earlier builds could mark an audit packet as permanently rejected on an
access refusal. After restoring the same device, Manager can retry that
packet only with matching evidence. The old marker identifies no packet.
Manager checks the complete local sequence from 1 through its saved end,
up to eight events per timer. It requires an exact acknowledgment and
fresh authorization before resuming protection. An already acknowledged
prefix can look like missing evidence because the old format kept no local
acknowledgment cursor. **Journal: auditoria incompleta** means to preserve
the files and reconcile with the server history before proceeding.
The requirement to retain every event from sequence 1 applies only to the old access refusal marker. Never
remove a denial, reservation or audit record to resume trading.

As of 0.20.1, the fingerprint represents a successfully read empty account as well as a non-empty one. Unreadable inventory still blocks new exposure. Journal canonicalizes the server name and compares broker names without regard to case at pairing. Manager accepts ASCII case differences in these two labels only. Manager removes surrounding whitespace from the terminal company and server labels before comparing them. Accents and interior spaces must match exactly. Journal 0.7.0 returns the verified terminal spelling on activation and in Guardian configuration. Login, currency, device and instance must match exactly. The instance in a lease request must equal the admitted terminal header before either classic or protected mode is confirmed. The first accepted lease binds the Journal account ID to the paired device locally. Later leases must match that stored binding.

## Verification

On a free chart of an isolated, connected, flat hedging demo, run
[Expiry](../Scripts/Chu_Guardian_Expiry_Tests.mq5). Check that a peer
blocks after loss of contact, a late reply stays blocked, and a fresh
sequence cannot release an older pending replacement. Run the
[pending](../Scripts/Chu_Pending_Tests.mq5) and
[exit](../Scripts/Chu_Exit_Tests.mq5) fixtures with the
[panel prerequisites](panel.md#check-canceled-previews). Check the
simulated conversion before and after deletion and the tighter stop,
partial close and full close with online permission unavailable.
Require zero failures. These scripts simulate the broker and network.
Record actual connected panel behavior separately.

Run [Chu_Guardian_Recovery_Tests.mq5](../Scripts/Chu_Guardian_Recovery_Tests.mq5) on an unused chart on a connected, flat hedging demo with Journal off. Expect 249 passes and zero failures. This no-order script simulates history and positions, using a unique `SJ007_T02_Recovery_*` folder under MQL5 Files for reservation and audit records. Check actual broker recovery separately.

For the consumption regression, start with an empty audit queue and a freshly refreshed protected lease in a demo sandbox. Call `GuardianPublishConsumption` during the UTC second of issue, then again at least one second later under the same valid lease. The first call should defer the sample. Flush the next event and check that Journal shows the new consumption with its actual observation time. After 120 seconds without new samples the view should return to unknown.

Run [Chu_Guardian_Lease_Tests.mq5](../Scripts/Chu_Guardian_Lease_Tests.mq5) in a connected hedging demo terminal to check case handling and rejection of unrelated identities. Require zero failures.

Run [Chu_Guardian_Inventory_Tests.mq5](../Scripts/Chu_Guardian_Inventory_Tests.mq5) on an isolated, connected hedging demo account before opening any positions or pending orders. Expect two consistent reads with no exposure. A skipped run leaves this check pending. The script never places orders.

The shared `tests/fixtures/guardian_v1.json` covers the decisions exercised by `Scripts/Chu_Guardian_Rules_Tests.mq5`. Run the [local checks](../README.md#local-checks) and follow the [joint QA checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md) for native compilation, script execution and demo scenarios. Keep uncertain reservations intact during QA.
