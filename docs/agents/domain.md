# Domain guide

Read the [glossary](../../GLOSSARY.md) and any relevant decisions under `docs/adr/`. Use the same terms in issues, tests, code and documentation. Flag conflicting decisions against the approved Spec before changing behavior.

- For panel or execution changes, check the [panel guide](../panel.md).
- For integration changes, compare the [connector](../journal-connector.md) and [Guardian](../guardian.md) guides with Journal's [MT5](https://github.com/loldlm1/sniper_journal/blob/main/docs/MT5-PROTOCOL.md) and [Guardian](https://github.com/loldlm1/sniper_journal/blob/main/docs/GUARDIAN-PROTOCOL.md) protocols at the revisions under test.
- For licensing, check the [license guide](../licensing.md) and [CHU1 contract](../licensing-crypto.md).

Keep refactors within the existing domain model and persistence design.
