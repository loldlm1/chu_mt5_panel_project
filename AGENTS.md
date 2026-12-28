# Chu Sniper Manager

Start with the task and Git status. Follow the installed Matt skills and the workflow in `$CODEX_HOME/workflow/README.md` (default `$HOME/.codex/workflow/README.md`). Keep documentation and review records in English. Preserve panel labels and wire formats.

## Agent skills

### Issue tracker

Use [GitHub Issues](docs/agents/issue-tracker.md) for Specs, tickets and dependencies. Keep progress and handoff evidence on the ticket or PR.

### Triage labels

Use [Matt's five states](docs/agents/triage-labels.md). Record unavailable labels in the issue body.

### Domain docs

This is a single-context MQL5 project. Follow the [domain guide](docs/agents/domain.md) for terminology, decisions and Journal contracts.

## Project boundaries

- Keep [the EA](Experts/Chu_Sniper_Manager.mq5) as the entry point and small, descriptive MQL5 modules in `Experts/ChuSniper/`. Avoid external libraries, unrelated infrastructure and generated reports.
- Preserve public inputs, chart behavior, symbol and magic filters, order and risk calculations, pending orders, partial closes, break-even and trailing. Refactors must preserve execution semantics.
- Preserve operator-directed Demo and Real retail hedging and permission checks under [Story #22](https://github.com/loldlm1/chu_mt5_panel_project/issues/22). Eligibility changes require explicit owner approval. **Never use live accounts or place real trades during development or verification.** Use demo or Strategy Tester only.

## Work and verification

- Use a review branch and PR. For an approved Story, use one integration branch and one draft PR through QA corrections. Keep it in draft until required checks pass, required reviews are complete and all actionable findings are resolved.
- For new work, use the installed Codex workflow at `$CODEX_HOME/workflow/execute.md` (default `$HOME/.codex/workflow/execute.md`). “Review and one PR” and “Verification ownership and cadence” are the sole authority for independent Standards and Spec reviews, corrections, evidence-based reassessment and the final suite.
- Check prose directly. For behavior changes, use Matt TDD and record RED and GREEN. Follow the [local checks](README.md#local-checks) and [QA handoff](docs/ROADMAP.md).
- EA acceptance requires a zero-error MetaEditor build and the manual behavior checks required by the approved scope. Record warnings and mark missing evidence **NOT RUN**. If MetaEditor is unavailable, report the exact blocker and request the user's compilation log. Static checks cannot establish runtime behavior.
- Require user acceptance and explicit authorization to squash into `main`. Verify the approved revision before merging and the result afterward. Release, Market publication and deployment each require separate approval.

## Versioning

- Use one version per merged code update, including its QA fixes. Before merge, update [CHANGELOG.md](CHANGELOG.md), [README.md](README.md) and the EA's `#property version`. Identify the version in the PR and squash commit. Use a matching Git tag where supported.
- Increment MAJOR for breaking changes, MINOR for features and PATCH for compatible fixes. Encode `MAJOR.MINOR.PATCH` as `MAJOR.YYY`, padding `MINOR × 10 + PATCH` to three digits (0.20.1 → 0.201). Carry after patch 9 or minor 99.
- For metadata-only changes after QA, verify the diff contains no executable changes. Disclose any uncompiled metadata. A Market compatibility claim requires a real compiler check.
