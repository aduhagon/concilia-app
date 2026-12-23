# D006 UX regression evidence — 2026-12-22

Runtime candidate: 336ee4eb1909c41df8c40a82d22f1df7b46475e7. [Workflow 51163315119](https://github.com/aduhagon/concilia-app/actions/runs/51163315119): all three jobs completed successfully (RPC 158013964003, application 158013964638, postgres 158013964769). 158/158 tests, 14 files; dependency audit zero reported vulnerabilities. Lint remains nonblocking: 102 findings (59 errors, 43 warnings), not a clean lint result.

Chromium document/body widths at 390, 768, 1366, 1920: 380, 758, 1356, 1910 respectively for new-review, decision-review and saved-review. All 12 checks passed. Synthetic XLSX import, atomic save, closure, independent approval, reopening, historical PDF and notifications passed. RPC fixture and integrated historical access explicitly passed; synthetic database recovery passed. Expected negative SQL tests logged denied transitions and duplicate keys; no unexpected failing job.

Limits: no visual screenshot inspection, no dedicated login recovery or dashboard failure injection checks yet, no representative customer Excel, no actual production restore. Browser tests use synthetic adapter and database. No runtime fixes necessary for this run; no production changes. Next: targeted dashboard/login tests and performance baseline before candidate consolidation.
