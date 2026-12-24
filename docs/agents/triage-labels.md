# Triage labels

Use one state and a category (`bug` or `enhancement`) on each triaged [issue](issue-tracker.md). If a state label is missing, write it in the issue body. Resolve conflicting states with the maintainer.

| State | Next step |
| --- | --- |
| `needs-triage` | Maintainer evaluates the request. |
| `needs-info` | Reporter supplies missing information. |
| `ready-for-agent` | Agent can take the next approved step. |
| `ready-for-human` | A person must implement the work. |
| `wontfix` | Maintainer has declined the request. |

On a Spec, `ready-for-agent` means ready to split into tickets. Story implementation requires approved tickets and explicit selection of that stage. Labels grant no merge authority.
