# CHU1 signed-license contract (v0.18.0)

Provisional until native MetaEditor/Tester evidence and independent security review.
Python uses Ed25519 (RFC 8032) through pyca/cryptography; only verification is ported into the EA. `LicenseEd25519.mqh` adapts the field/group arithmetic, scalar reduction and SHA-512 compression of TweetNaCl, as distributed in https://github.com/dominictarr/tweetnacl/blob/dc70db6d4c0659294c1bbb374166382945b73c1b/tweetnacl.c (blob 14fb270854188f2fcde066c326f85732849ec3f2). MIT notice below. Changes: explicit 64-bit limb structs and array references instead of C pointers, signed floor division, verification-only routines, fixed one-block SHA-512 (R || A || message; message <=47 bytes), canonical scalar and round-trip point checks, prime-order nonidentity public key and R checks. Do not reuse the restricted hash as a general SHA-512 library. No RNG or signing in MQL5.

`CHU1.` + unpadded canonical base64url of exactly 91 bytes (127 ASCII characters total). Signed payload is exactly 27 bytes, big endian:

| Offset | Bytes | Meaning |
|---|---:|---|
| 0 | 3 | product/domain + format bytes `43 48 01` |
| 3 | 8 | positive MT5 ACCOUNT_LOGIN <= 2^63-1; zero means universal |
| 11 | 8 | UTC seconds at issue, 1..32535215999 |
| 19 | 8 | expiry UTC seconds, zero lifetime; otherwise > issue, <=32535215999 |
| 27 | 64 | Ed25519 signature of bytes 0..26 |

A finite license is valid from issue inclusive to expiry exclusive; each day is 86400 seconds. The EA uses TimeGMT (tester uses simulated server time; live clock can be tampered with). No activation or revocation server. One embedded owner public key; the tracked include contains the owner-authorized public key. An empty or invalid public key fails closed. RFC test keys in the tests are deliberately public fixtures and NEVER used by the EA production build. Previous releases are unaffected. Account IDs can collide between brokers; universal licenses are transferable by design.

## Verification evidence / required checks
The Python suite signs and verifies tokens, checks RFC 8032 and malformed/expired/cross-account cases. A C++ syntax-only adaptation of the MQL arithmetic can be compared with Python as an additional local check; this is not native MQL5 compilation or runtime proof. Compile and run `Scripts/Chu_License_Tests.mq5` in the owner's MetaTrader on the final PR SHA (62 checks). The runner exercises incorrect keys, identity/order-four/noncanonical R and A encodings, S at/above group order, noncanonical base64url tail bits, eight invalid but validly signed claims and maximum supported valid claims. The Python fixture test independently verifies signatures and invalid fields; it does not execute MQL5. All adversarial signing fixtures use only the public RFC test seed. Independent review of the crypto adaptation and full order-path changes is required before merge. Never certify the port based solely on the Python/C++ checks.

## Upstream license
Copyright (c) 2015 Dominic Tarr

Permission is hereby granted, free of charge,
to any person obtaining a copy of this software and
associated documentation files (the "Software"), to
deal in the Software without restriction, including
without limitation the rights to use, copy, modify,
merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom
the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice
shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR
ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
