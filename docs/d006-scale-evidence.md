# D006 scale evidence — 2026-12-22

Candidate 13482a464dee8e8c14c6e6eafeecdcc69efc8590. Workflow https://github.com/aduhagon/concilia-app/actions/runs/51164321862: postgres 158017486203, rpc 158017486708, application 158017487123 all completed success. Explicit RPC fixture and integrated historical access PASS. 161/161 tests, duration 1.26 s, build 9.0 s, lint 101 (59 errors, 42 warnings). Browser synthetic XLSX, atomic save, closure, independent approval and reopening PASS.

| Rows | Exact unique key pairs | Motor elapsed ms |
|---:|---:|---:|
| 1000 | 500 | 4.96 |
| 5000 | 2500 | 16.36 |
| 10000 | 5000 | 75.26 |

All three scale assertions passed (row count, unique IDs, company state and reciprocal match IDs). Single sequential synthetic measurement per size, not p95, not production, excludes Excel parsing, network, SQL persistence and browser rendering. No proven performance defect; no runtime correction. Growth between 5000 and 10000 is 4.60x for 2x rows; cannot establish asymptotic complexity from three samples. Next prioritize mixed/unmatched, amount/date and ambiguous grouping cases, repeated timing with correctness checks, then end-to-end measurement. Do not relax grouping limits or accounting controls. No production changes, no rerun requested, no additional infrastructure.
