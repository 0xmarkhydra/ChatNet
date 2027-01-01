# SOCCO-247 — Security scan record

On 2026-12-20 the team scanned source snapshots. The scan excluded Git history and running systems.

| Branch | SHA |
|---|---|
| origin/main | `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9` |
| refactor/solid | `d8e320826ed0369a6acca854f179d37e73104465` |

| Tool | main | solid |
|---|---|---|
| Gitleaks 8.24.3 | 7 signals | 7 signals |
| govulncheck 1.10.0 | 12 IDs with function traces | 12 IDs with function traces |
| OSV Critical | 14 | 14 |
| OSV High | 38 | 38 |
| OSV unscored | 27 | 27 |
| gosec 2.30.0 HIGH | 13 | 12 |
| Semgrep 1.190.0 | 35 findings, 21 scan errors | 31 findings, 25 scan errors |

OSV covered Go, npm and Flutter manifests. Findings do not establish exploitability. Semgrep used p/default and reported timeouts or partial parsing. Plane issue SOCCO-247 records triage. Critical and High findings required review and a repeat scan.
