# D005 — Frozen technical candidate / release decision
Validated candidate: a202a905f0ab634c758ed66b506ebfc71452dabf
Regression: https://github.com/aduhagon/concilia-app/actions/runs/50697276572
Decision: GO for isolated technical acceptance; NO-GO for production.
Evidence: both jobs succeeded, 158/158 unit tests, production build/typecheck, npm audit --omit=dev zero known vulnerabilities, synthetic workbook pilot (six rows, residual zero), exact consolidated SQL save including authorized tolerance override rejection, historical protection, restore with evidence fingerprints in disposable PG17. Main verified unchanged: 0dc8d8d09a9820a32c47305a3bec304681fdf826.
## Mandatory release blockers
1. Full actual schema/RLS/grants/triggers/RPC compatibility and exact migration registry. Synthetic browser adapter and reconstructed database do not establish production parity.
2. Actual independent backup restoration, without overwriting main or buying infrastructure. Owner screenshot establishes availability only.
3. Representative anonymized accounting acceptance and responsible accountant signoff.
4. Residual template execution revision binding, nonexact classification rules, historical authenticated read/export, expected account completeness, save retry and closure residual policy. Resolve or obtain explicit risk disposition based on severity; no silent waiver.
5. ESLint 105 findings (60 errors,45 warnings), nonblocking inventory, not clean lint; review material defects.
6. Explicit release authorization, cutover and rollback readiness.
Scope frozen; do not add noncritical features. Existing synthetic evidence is not an approval to publish. No production write, merge, deployment or paid infrastructure.
