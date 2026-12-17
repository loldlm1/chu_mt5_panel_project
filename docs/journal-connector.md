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
5. Revoke a device in Journal before replacing it. On a rejected token, enter a
   new pairing code; the old device's packets are preserved, not re-labelled.
   If pairing succeeded but its response was lost, revoke and pair again.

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
from a complete stable live inventory. Historical deletion is sent only for an
explicit terminal deletion notification when the current fact is unavailable.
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

## QA status

Source safeguards: `python -m unittest discover -s tests -v`. The separate
`Scripts/Chu_Journal_Wire_Tests.mq5` contains pure wire fixtures for MetaEditor /
terminal validation. **Compilation, fixture execution in MQL5, actual demo
WebRequest, disconnect/restart, file-system behavior and latency: NOT RUN —
deferred by the owner to Codex at completion of the roadmap.** Static checks are
not runtime evidence. Verify demo partial fills/closures, broker corrections,
external trading, duplicate ACKs, lost responses, 401/409/422, saturated queue,
restart, account switch, and uninterrupted trailing before production.
