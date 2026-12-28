# Sniper Journal connector (SJ-004, protocol 1)

Optional read-only reporting integrated in Chu Sniper Manager. Trading and
licensing behavior are unchanged. No order execution is exposed by Journal.

## Setup

1. In Journal, select the account with exact broker company and currency and
   generate a single-use pairing code. Use a demo account for validation.
2. Add the Journal HTTPS origin to the terminal's WebRequest allowlist. Set
   `JournalEnabled=true`, `JournalOrigin` (no trailing slash/path) and
   `JournalPairingCode`. Do not share the EA settings or logs containing secrets.
3. The sender pairs and stores its device token in the terminal's private MQL5
   Files sandbox. Clear the consumed code from inputs. Only one chart per
   terminal/account owns the sender lock; enabled Manager charts can record
   accepted idea IDs. Other charts and manual trades are captured account-wide.
4. Confirm historical broker offset only for a verified broker-wall interval
   (`JournalBrokerOffsetMinutes`, `JournalOffsetFrom`, `JournalOffsetTo`). The
   default is unknown. Never apply today's offset to older records. Resolve
   remaining unknowns in Journal. UTC for equity snapshots comes from the
   terminal host clock; ensure it is synchronized.
5. Revoke a device in Journal before replacing it. The old device's packets
   stay with that device. If pairing succeeded but its response was lost,
   verify the linked device in Journal, revoke it and pair again.

## Identify the sender

Only the chart holding the account lock sends. **Journal: emisor local**
identifies that chart. Check the latest heartbeat and history in Journal to
confirm delivery. **Journal: no envia | revisa emisor** means this chart
does not send. Another chart may own the lock, or file access may have
failed. Hover over the row for recovery steps. The role is independent of
the Manager license and Guardian authorization.

If the sender closed, the remaining charts do not take over automatically.
When it is safe to reinitialize the EA, check that no other sender is active,
then verify the exact broker account, Journal origin and confirmed offset
settings. Leave the consumed pairing code blank. In the chosen chart's F7
inputs, apply `JournalEnabled=false`, reopen F7 and apply `true`. Accepting
unchanged inputs may leave the old role in place. Do not interrupt active
protection or discard unresolved reservations to change senders.

Confirm the same device, a fresh heartbeat, pending work and acknowledged
history in Journal. Reconcile activity during the gap. If the chart still
cannot send, check file access and the Experts log. Preserve the private
files and never copy credentials between charts or origins.

**Journal: acceso rechazado** can mean either suspension or revocation.
Check the account and device in Journal before acting.

- If archived, restore the account first. If the device is still active,
  keep its original origin and leave the pairing code blank. When safe,
  apply the off/on sequence above on the sender. Verify the same device,
  fresh heartbeat, acknowledged history and Guardian status.
- If revocation is confirmed, restoring the account cannot restore that
  device. Reconcile earlier facts before using a new single-use pairing
  code in F7. Clear the consumed code and verify the replacement device.
- If you cannot confirm either condition, preserve the files and investigate
  the refusal before changing credentials.

For **revisa archivos** or **revisa cola rechazada**, preserve the private state and
queue. Check file access and the Experts log before attempting recovery.
Changing senders does not resolve a rejected packet.

## Delivery and recovery

The trading callback records bounded references only. The existing timer runs
trailing, rendering and panel-state persistence before optional sync work, and
skips sync during chart gestures. One HTTP request at a time; WebRequest timeout
1 s, retry backoff 5–300 s. HTTP and disk operations are not placed in the
transaction callback; WebRequest is synchronous and real scheduling latency is
not validated yet. The Strategy Tester does not send anything.

The account/origin scoped state reserves versions durably before writing a
checksummed packet. The 64 MiB outbox retries the exact packet, validates ACK
IDs/checkpoint, commits its cache/cursor, then removes the packet. An interrupted
write, corrupt checksum or permanent rejection retains files and stops sending.
Keep the `CSJ` directory private; it contains the device token and broker facts.
No broker password is requested. Do not copy tokens to another terminal.

The scanner uses half-open daily history intervals, bounded pages and ACKed
checkpoints. Restart resumes the last ACKed interval, not a speculative cursor;
repeat scans and a rolling audit handle missed/late history facts. The initial
range includes a one-day margin before account basis to avoid timezone loss.
Live positions are identified by POSITION_IDENTIFIER; closure is observed only
from a complete stable live inventory. Manager checks the position tickets,
stable identifiers and order tickets across pages, including unchanged rows.
A second pass verifies membership before reporting missing positions or
advancing a history checkpoint. It shares the eight-row budget per timer
with the first pass, so a large inventory takes additional timer cycles.
A failed or inconsistent read leaves the previous evidence available for retry.
Historical deletion is sent only for an
explicit terminal deletion notification when no current fact is found.
An unreadable selected order or deal retains its notification for retry.
Position/order/deal changes use exact string tickets; MT5 binary-double values
are serialized to the protocol's 8 decimal places. Unknown historical offsets
are not guessed. Heartbeat is 30 s, snapshots 60 s; stale state is 120 s.

Persistent idea mapping records accepted Manager order/deal IDs without changing
broker comments. Group mode joins a single known same-side idea; ambiguous or
external/historical entries are not guessed. If references overflow, the sender
records a gap, rescans history, and retains an error flag for manual review of
possibly missed deletion notifications. A hard crash before the next timer can
lose an unpersisted callback; broker history recovery cannot prove deletion
from an absent historical page. Do not interpret absence of errors as proof of
complete reconciliation. Retain the queue on errors, inspect the Journal and
broker data, and recover before clearing local files.

## Verification

Run the [local checks](../README.md#local-checks), compile and execute
`Scripts/Chu_Journal_Wire_Tests.mq5`, then follow the
[joint QA checklist](https://github.com/loldlm1/sniper_journal/blob/main/docs/QA-EXTERNAL.md)
on demo. Verify WebRequest, latency, partial fills and closures, broker corrections,
external activity, duplicate ACKs, lost responses, 401/409/422, saturated queue,
restart, account switch and uninterrupted trailing before production.
