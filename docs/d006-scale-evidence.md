# D006 scale evidence — 2026-12-22

Candidate 13482a464dee8e8c14c6e6eafeecdcc69efc8590. Workflow https://github.com/aduhagon/concilia-app/actions/runs/51164321862: postgres 158017486203, rpc 158017486708, application 158017487123 all completed success. Explicit RPC fixture and integrated historical access PASS. 161/161 tests, duration 1.26 s, build 9.0 s, lint 101 (59 errors, 42 warnings). Browser synthetic XLSX, atomic save, closure, independent approval and reopening PASS.

| Rows | Exact unique key pairs | Motor elapsed ms |
|---:|---:|---:|
| 1000 | 500 | 4.96 |
| 5000 | 2500 | 16.36 |
| 10000 | 5000 | 75.26 |

All three scale assertions passed (row count, unique IDs, company state and reciprocal match IDs). Single sequential synthetic measurement per size, not p95, not production, excludes Excel parsing, network, SQL persistence and browser rendering. No proven performance defect; no runtime correction. Growth between 5000 and 10000 is 4.60x for 2x rows; cannot establish asymptotic complexity from three samples. Next prioritize mixed/unmatched, amount/date and ambiguous grouping cases, repeated timing with correctness checks, then end-to-end measurement. Do not relax grouping limits or accounting controls. No production changes, no rerun requested, no additional infrastructure.

## Extended regression — workflow 51164935200

Candidate 97ad095b7e9f93116d42686f8204c8a1bed20134. Jobs application 158019609661, RPC 158019610085, postgres 158019610344 all success. 170/170 tests, 3.56 s suite, 9.2 s build, zero reported dependency vulnerabilities, lint 101 (59 errors, 42 warnings). RPC and historical access PASS; browser synthetic XLSX save, closure, independent approval and reopening PASS.

| Rows | SCALE key ms | SCALE_AMOUNT unique ms | unmatched ms | ambiguous ms |
|---:|---:|---:|---:|---:|
|1000|12.50|7.15|2.56|38.02|
|5000|22.38|13.22|12.54|617.49|
|10000|69.94|27.73|11.73|1917.14|

All correctness assertions passed. Dense equal-amount/date ambiguity is a measured relative bottleneck (69.1x unique at 10000 rows); no agreed latency SLA breached. Single sample per scenario, synthetic, motor only. Existing nearest search scans dense amount ranges; evaluate safe early termination only when minimum possible distance is tied and candidate-count audit semantics are preserved, or indexed aggregation with equivalent decision evidence. No runtime changes warranted without equivalence tests and repeatable baseline. T06 remains open for bounded grouping and end-to-end measurements; existing grouping cap 25 on multiple side is a functional limitation, not a newly proven defect. No production changes or redundant execution.

## Optimized regression — workflow 51165775314

Candidate 7d05f2e9efe3cd9e19512c90aff33b9f6889127f. Application 158022518740, RPC 158022519217 and postgres 158022519486 all success. 170/170 tests, suite 2.18 s, build 13.1 s, zero reported dependency vulnerabilities, lint unchanged 101 (59 errors, 42 warnings). RPC, historical access and synthetic browser save/closure/approval/reopening PASS.

| Rows | SCALE key ms | SCALE_AMOUNT unique ms | unmatched ms | ambiguous ms |
|---:|---:|---:|---:|---:|
|1000|10.40|10.10|5.35|5.06|
|5000|32.60|24.87|13.20|11.97|
|10000|68.89|53.03|22.98|32.56|

Dense ambiguity at 10000 rows improved from 1917.14 to 32.56 ms (98.30%, 58.88x). Unique/unmatched timings increased in this single run; runner variability and lack of repeated samples preclude attributing regressions. Early exit only on two compatible candidates tied at zero date distance; no accepted pair can result from that search, so accepted-pair candidate counts remain fully scanned. Existing assertions pass; dedicated mixed-distance/evidence equivalence test remains desirable. T06 open for grouping boundary measurements and end-to-end timing, representative Excel and repeated samples. No additional runtime correction, production change or rerun.

## Grouping and reciprocal evidence — workflow 51176775031

Candidate 3f7c69cc65cf4ed1861e2d2fced79c445da02f03. All three jobs success: application 158060535249, RPC 158060535104, postgres 158060534842. 176/176 tests, 2.22 s suite, 16.0 s build, zero reported dependency vulnerabilities; lint unchanged 101 (59 errors, 42 warnings). RPC and historical access PASS; synthetic browser save, closure, independent approval and reopening PASS. Dedicated accepted candidate count, positive-distance tie and reciprocal ambiguity assertions passed. GROUP 5 candidates 0.07 ms, 25 candidates 0.12 ms, 26 candidates 0.08 ms (cap correctly suppresses suggestion). Single easy synthetic boundary case per size, not worst-case combinatorial benchmark. No runtime correction. T06 pending integral browser timing; no production changes.

## Integral baseline — workflow 51177237919

Candidate 6deb61b3d5a9a5e00f0a4405e5ce8451a0882877; all three jobs successful, RPC and historical access PASS. Application log excerpts:

```text
2026-12-22T21:42:50.5331019Z ✓ Compiled successfully in 10.3s
2026-12-22T21:43:06.2108436Z found 0 vulnerabilities
2026-12-22T21:43:15.2224792Z ✖ 101 problems (59 errors, 42 warnings)
2026-12-22T21:43:17.4333753Z       Tests  176 passed (176)
2026-12-22T21:43:17.4338001Z    Duration  1.63s (tests 70%, import 14%, transform 12%, worker 4%)
2026-12-22T21:43:33.9322955Z D006 E2E rows=4 upload_dispatch_ms=31.93 execute_to_review_ms=146.73 save_to_confirmation_ms=139.76 active_segments_ms=318.41
2026-12-22T21:43:34.0552832Z BROWSER PASS: two real XLSX uploads, four movements, two decisions, source SHA-256 and atomic SQL save
2026-12-22T21:43:35.9327023Z BROWSER PASS: bad password denied; correct operator closure; approval not offered to operator
2026-12-22T21:43:37.7761118Z BROWSER PASS: independent supervisor approval, persisted identity and current SQL digest
2026-12-22T21:43:38.6497709Z BROWSER PASS: controlled reopening, previous signatures retained and displayed historical, audit and history persisted
```

Four synthetic movements, local browser adapter and disposable PostgreSQL. Upload dispatch is not isolated parsing; execute-to-review includes processing and UI polling; save-to-confirmation includes adapter and SQL. Active segments exclude manual review and are not total wall clock. T06 synthetic technical baseline complete; representative Excel, repeated measurements and production latency remain pilot acceptance items. Proceed to T07 risk-based lint triage, no runtime change or production publication.
