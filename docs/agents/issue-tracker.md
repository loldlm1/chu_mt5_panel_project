# GitHub Issues

Use [Manager issues](https://github.com/loldlm1/chu_mt5_panel_project/issues) for Specs and tickets. Before writing, verify that `gh repo view --json nameWithOwner` identifies `loldlm1/chu_mt5_panel_project`. **PRs as a request surface: no.** Qualify cross-repository references with the repository name.

- **Plan.** Publish the approved parent Spec, then one issue per ticket in dependency order. Use native sub-issues and dependencies where available. Otherwise include `Part of #<parent>` and `Blocked by #<issue>` in the ticket body.
- **Start.** Read the Spec, ticket, comments and [triage state](triage-labels.md). Verify each prerequisite is integrated and its acceptance evidence passes. Its issue may stay open until merge.
- **Close.** Include closing references for fully covered issues in the Story PR. Verify closure after the accepted, authorized merge. Keep incomplete work open.
