# Chu Sniper Manager

MetaTrader 5 Expert Advisor for preparing orders and managing positions from a chart. **v0.21.0** (MQL5 `0.210`) · [Changelog](CHANGELOG.md) · [Roadmap and QA](docs/ROADMAP.md)

**Use an isolated demo hedging account for setup and testing.** The EA supports operator-directed trading on Demo and Real retail hedging accounts. Netting and contest accounts are view-only. Never use live accounts for verification.

## Build (MetaEditor)

1. Copy the contents of `Experts/` and `Scripts/` into the matching folders in the demo terminal's `MQL5/` directory. Preserve the header paths.
2. Follow the [license setup](docs/licensing.md) to check the public key. Open [Chu_Sniper_Manager.mq5](Experts/Chu_Sniper_Manager.mq5) in MetaEditor and press **F7**.
3. Check the compiler log for zero errors and record any warnings. Attach the EA to a demo chart. For Journal 0.7.0, use the [online activation steps](docs/journal-connector.md#setup). For standalone use, leave Journal off and enter your **License Key**. Keep chart settings and presets private.

For command-line builds on Windows, run `MetaEditor64.exe /compile:"<full path>/Chu_Sniper_Manager.mq5" /log`.

## Using the panel

**Comprar** and **Vender** prepare a draft. **Quick BUY/SELL** sends a market request immediately using the current risk settings. A new panel defaults to 1% of balance per entry. Check restored settings before use. **Stop (puntos) = 0** requests no initial stop loss and provides no loss limit.

| Guide | What it covers |
| --- | --- |
| [Panel](docs/panel.md) | Drafts, partial pending results, broker limits, break-even, take profit, trailing and saved settings |
| [Offline licensing](docs/licensing.md) | Activation, expiry, renewal and license checks |
| [Journal connector](docs/journal-connector.md) | Optional account-wide reporting, pairing and sync recovery |
| [Guardian](docs/guardian.md) | Optional local limits, broker receipt recovery and incomplete audit queues |

## Local checks

Run `python -m unittest discover -s tests -v` from the repository root for structural and shared contract checks. For the optional [license service](license-bot/README.md), install its test dependencies and run `python -m pytest -q` in `license-bot/`. Both suites run without production credentials.

Run the [ten native checks](docs/ROADMAP.md#native-checks) before opening any demo positions. Verify numeric edits and restored values on a native demo chart. See the [visual Tester build 6416 observation](docs/panel.md#visual-tester-on-build-6416). Keep license keys out of Tester presets.

**Joint QA remains open.** See the [handoff](docs/ROADMAP.md) for native MetaEditor, demo and Strategy Tester checks.
