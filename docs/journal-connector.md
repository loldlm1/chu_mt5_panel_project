# Sniper Journal connector (SJ-004, protocol 1)

Manager 0.21.0 can report account activity to Journal 0.7.0. Journal
never submits orders. When Journal is off, [standalone licensing](licensing.md)
remains independent. A standalone key cannot authorize Journal.

## Setup

1. Sign in to Journal, open MT5 and install a supported Manager EX5. Use
   a demo account for validation. Select the matching Journal account.
   Check the broker company, server, decimal login and currency against
   MT5. Issue a 30-day online license. Correct any mistake before pairing.
2. Allow the exact HTTPS origin shown with the Manager download in the
   MT5 WebRequest list. The standard build uses
   `https://sniperjournal.duckdns.org`. If no address is shown, confirm it
   with the service administrator. The browser address can differ.
   Set `JournalEnabled=true` and `JournalOrigin` to that exact origin
   in F7. A different origin, path or trailing slash stops the connector.
   A private build compiled with `CHU_JOURNAL_QA` accepts **only**
   `https://127.0.0.1:18443`. Never distribute a QA build to clients.
3. Generate a single-use code in Journal. Paste it into `JournalPairingCode`
   within ten minutes. Keep inputs private. Never save a preset with
   credentials. Manager verifies the account and version, stores a pending
   bearer in the terminal's private Files sandbox and finishes pairing.
   The initial date must be from 1970-01-03 through 3000-12-31. Correct it
   in Accounts before pairing. If history has locked the date, keep the
   records and ask the administrator to reconcile the account.
   Clear the code after pairing. Check the first heartbeat in Journal.
   Even an account with no trades can confirm contact and send history.
4. Confirm historical broker offset only for a verified broker-wall interval
   (`JournalBrokerOffsetMinutes`, `JournalOffsetFrom`, `JournalOffsetTo`). The
   default is unknown. Never apply today's offset to older records. Resolve
   remaining unknowns in Journal. UTC for equity snapshots comes from the
   terminal host clock. Ensure it is synchronized.
5. After interruption restart the same terminal with its private files.
   An unfinished attempt can complete without re-entering the code. A lost
   pairing reply is recovered through the saved bearer. If the code expired
   before pairing, generate another one. Revoke a device in Journal before
   replacing it. The original packets stay with their device.

### Continuing an earlier HTTPS deployment

Keep the original terminal, account, exact origin, private files and offset
settings. Leave `JournalPairingCode` blank for an existing pairing. If the
download lists a different address, stop and request an approved build for
the original service. Switching the address selects a different queue.
Never move credentials, rename packets or change the address to try a new
service. If the original service no longer exists, ask its administrator to
reconcile outstanding work and Guardian reservations before replacement.

For an existing service at a previously supported HTTPS origin, its operator
can build a separate EX5 for that one address. Prepend the following line
to private build copies of the EA and wire script, substituting the verified
original origin for this **synthetic example**.

```mql5
#define CHU_JOURNAL_DEPLOYMENT_ORIGIN "https://prior.invalid"
```

Check the remaining source against the approved revision. Use no QA define.
Compile, verify the wire script accepts the exact origin and rejects unrelated
ones, and run the expiry script built for that profile on an isolated demo.
Check recovery of the original queue, including its cursor and pending packet.
Confirm the approved release's `origin` metadata and EX5 digest match the
artifact on that service. Store separate service profiles in separate release
directories. Verify the same device, fresh admission, Guardian configuration
and replay acknowledgments before resuming normal operation. Each build has
one fixed destination. An EA input cannot extend it.

### Private loopback build

Use an isolated, flat hedging demo and a fresh chart. Keep algorithmic trading
off. Use a disposable Journal database, private HTTPS certificate and the
exact loopback WebRequest origin above. Never add a global trust exception.
Keep the QA EX5 and its approval list out of the public distribution.
Use `"origin": "https://127.0.0.1:18443"` in the private release entry. Verify
that the MT5 page shows this address even from a different browser origin.

In a private staging tree, prepend the single line `#define CHU_JOURNAL_QA 1`
to a copy of `Experts/Chu_Sniper_Manager.mq5` named
`Experts/Chu_Sniper_Manager_QA.mq5`. Verify that the remaining source and
headers match the candidate. Compile that copy and repeat the same procedure
for `Scripts/Chu_Panel_Status_Tests.mq5`. On build 6410 the MCP compiler's
`defines` option alone left the standard profile active. Require the native
script's loopback isolation assertion to pass before testing the private EA.
Compile the standard profile from unmodified sources.

The QA profile requires a demo hedging account. It uses
`MQL5/Files/CSM_QA/` for the panel and all Journal and Guardian records,
separate chart objects and temporary permissions. Check that the directory
is unused before a fresh run. Preserve it for same-run reactivation, reconnects
and repeated charts. Never copy device credentials or prior grants into it.
Existing installations still use `CSJ/` and their original panel records.
Use **only** the QA profile on the participating charts. Revoke the temporary
device and close those charts before retiring the isolated files.

## Online permission

Manager strips surrounding whitespace from the broker company and server
labels for online activation, pairing and Guardian. Interior spaces and
accents remain significant. The original, untrimmed terminal labels still
identify the same private files, queue and terminal instance.

An approved version and protocol, active account license, matching terminal
and live heartbeat are required for online use. Manager revalidates the
saved device after startup. The sender shares a short permission across
enabled charts using temporary terminal variables scoped to its version,
origin, terminal, account and device. It expires on either clock at the
earlier of 120 seconds from sending the heartbeat or the remaining whole
license seconds. A refusal or sender shutdown clears permission. A terminal
restart requires a new exchange. A revocation made on the web becomes
known locally on the next refused request or expiry, whichever comes first.

**Actualiza Manager** calls for the supported EX5 from Journal. **Revisa
licencia** means to check the selected account's online license. **Revisa
cuenta y moneda** calls for the original broker, server, login and currency.
Keep the queue and credentials intact while resolving a refusal. New
exposure requires separate Guardian checks. Protective improvements,
reductions and closes remain subject to normal broker checks.

## Renew or end a license

On the signed-in Journal MT5 page, select the matching account. Renewal
adds 30 days and keeps any remaining time. For a paired device, start the
supported Manager on the original terminal. After a required update, even
a refused activation can report that installed build for renewal. Without
a paired device, enter the installed Manager version in Journal.

- **Licencia caducada** (403 `license_expired`) or **licencia revocada**
  (403 `license_revoked`) stops access. Renew in Journal. Keep the original
  pairing and queue. Check for a fresh heartbeat and Guardian authorization.
  A deliberate pause still needs **Allow reconnection**.
- **Cuenta archivada** (401 `account_archived`) calls for restoring the
  account. Restart an existing device without a pairing code when safe.
  If still unpaired after restoration, generate a new code. Archiving
  invalidates the previous attempt.
- **Dispositivo revocado** (401 `device_revoked`) means the device itself
  lost access. Reconcile its evidence before pairing a replacement.

Revoking a license stops sync and invalidates pending pairing codes.
It preserves the device pairing, history and other accounts. To release
a place temporarily use **Disconnect** instead.

## Switch connected accounts

A signed-in Journal user can save and license as many accounts as needed
and connect five at once. Charts on the same account share one sender.
The first accepted heartbeat consumes a place. A pairing alone consumes
none. Manager keeps the session ID in memory and checks that the heartbeat
reply matches it. Only a heartbeat refreshes contact. At 120 seconds
without contact Manager must request admission again.

- **5/5** means all five places are in use. Open **MT5** in Journal,
  review the broker, server and login and choose **Disconnect** on one
  account. Confirm the choice. Other accounts continue syncing.
- **Pausa** means the owner disconnected this account. Its license,
  pairing, saved history and pending packets remain. To switch back,
  choose **Allow reconnection** in Journal. Manager automatically retries
  when running. The server checks availability again.
- **Reconectando** means Manager needs a fresh session. Keep the saved
  device and private files. Check the next heartbeat, pending imports and
  Guardian authorization after reconnecting.

An explicit disconnect takes effect immediately on the server. As with
revocation, local online permission ends on the first refusal or its own
deadline. The sender retains both sync and Guardian packets for retry.

## Identify the sender

Only the chart holding the account lock sends. **Journal: emisor local**
identifies that chart before activation. **Journal: no envia | revisa emisor**
means this chart does not send. Another chart may own the lock, or file
access may have failed. Hover over the row for recovery steps.

After activation, read the sender row separately from Guardian authorization.

- **Contacto reciente** means the last matching heartbeat reply is still
  fresh. Manager sends a heartbeat every 30 seconds. Verify acknowledged
  history and any reconciliation work separately.
- **Historial pendiente** means a recent heartbeat and unfinished backfill
  or queued evidence. Leave Manager running until delivery is confirmed.
- **Revisa sincronizacion** means the sender reports a problem despite
  recent contact. Keep the queue and check the MT5 page.
- **Sin contacto** means Manager no longer has a fresh confirmation. It
  retries automatically. A lost reply can leave the account visible in
  Journal until 120 seconds after the last heartbeat the server accepted.
  A restart rechecks the saved device and requests admission if needed.
  Keep the original outbox for replay, including after a lost ACK.
- **Pausa** requires the owner to [allow reconnection](#switch-connected-accounts).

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
write or corrupt checksum retains files and stops sending, including heartbeats.
A permanent rejection stops packet delivery. Manager keeps the rejected
packet on disk and reports a transport error while contact is possible.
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
