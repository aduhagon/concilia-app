# D005 — Release candidate / NO-GO
Base D004: 21f9d43a04a8d0148566dfb735342ed9e77be2aa; regression 50677954419 passed 148 tests, isolated PG and four browser checkpoints; 12 viewport measurements without document overflow. No production changes, no main merge or deployment. Functional scope frozen.

## Release gates
- P0: exact production schema compatibility, full grants/policies/triggers/constraints and remaining privileged RPC review. Synthetic fixture is not production clone.
- P0: verified real backup inventory and isolated restoration, agreed RPO/RTO. No destructive rollback.
- P0: accounting acceptance with representative anonymized bilateral ledgers and independently expected outcomes; synthetic results insufficient.
- P0: resolve residual incomplete group search ambiguity, stale inputs after import, persistent decision evidence and closure consistency; evaluate period closure RPC. No bypass of controls.
- P1: human usability, manual, onboarding, controlled reopening edit workflow or explicit scope exclusion.
- P0: final dependency audit, full regression at exact candidate SHA, explicit publication authorization.

Evidence: D003 performance run 50676584602, D004 run 50677954419. Main baseline 0dc8d8d09a9820a32c47305a3bec304681fdf826. D002 rollback runbook remains authoritative. Do not label candidate production ready until gates are evidenced.

D005 baseline regression 50678265234 passed. Notification candidate: legacy RPC client execution revoked; direct writes revoked except recipient-scoped read flag (existing RLS); notification inserted atomically from authoritative transition history, same active group, no browser-supplied recipient. Candidate not included in D002 migration package yet; confirm other notification callers, production policy compatibility and grants, failure/rollback and full CI before release. Notification failure will roll back transition by design.

Invitation candidate: 256-bit Web Crypto tokens, issuer captured, supervisor only operative, admin operative/supervisor, immutable roles and revoke-only client updates, issuer revalidation during service claim. Legacy/admin invitations may fail closed; trusted superadmin onboarding compatibility and actual SELECT policy still need separate audit. Test fixture deliberately broad SELECT is not full RLS acceptance. Notification regression 50678572031 passed. New CI pending.

D005 administrator candidate serializes set_usuario_activo by organization row lock and tests concurrent deactivation in PostgreSQL. Scope is this RPC only: other privileged write paths, superadmin eligibility, group suspension/reactivation and full schema compatibility remain open. CI pending; no production application.

Group suspension candidate preserves per-user active state in internal marker, uses same organization row lock, denies explicit superadmin user activation while suspended, repeat operations idempotent. Existing inactive groups have unknown pre-suspension state: fail closed, require reviewed recovery. Remaining release blockers: restrict marker writes and direct profile mutation/activation paths, verify group RLS and service RPC guards, test real schema. This is partial group hardening only, not full access suspension acceptance. Prior admin regression 50689205778 passed.

Group regression 50689896704 passed. Added candidate profile-write guard (marker protection, immutable group, suspended insert/update denial including service_role). Must verify production role grants, definer ownership, direct group writes, Auth and service operation paths, lock ordering/deadlock regression and consolidated migrations before release. CI pending.

Group profile-write regression 50690209286 passed. Added candidate existing-session RLS helper checks for active group and direct group flag write guard. Synthetic session identity fixture only, not full Auth or all RLS coverage. Remaining: independent policies and privileged RPCs, service operation race/lock order, onboarding compatibility, actual migration rehearsal and recovery. CI pending.

Group session regression 50690568005 passed (synthetic helpers, not exhaustive access). Period candidate: nonempty and all approved required; shared period lock for insert/state transition; direct status guard; audit evidence. Conservative policy decision: empty periods denied, closed period reopening denied, no privileged reopening route yet. Needs explicit functional acceptance, concurrency test, actual schema/policy compatibility and assessment of delete/non-state updates, expected account completeness and legacy null periods. CI pending.

Period baseline regression 50690797169 passed. Added two real PG connection schedules: closure first denies subsequent reopening; reopening first denies closure after waiting. Asserts final period/state and audit count. Test uses synthetic minimal schema and service-role state UPDATE, not the complete D002 transition RPC. CI pending. Expected account completeness remains unresolved.

Period concurrency run 50691042699 passed. Consolidated D002 plus eight D005 SQL candidates into one transaction; added exact-package SHA256 and integration fixture with historical header preservation and transition/notification/signature/period closure. Synthetic schema only; actual production compatibility, full RLS, real backup/restore, migration history registration and remaining functional gates still NO-GO. CI pending.

Consolidated regression 50692723211 passed. D005 motor fail-closed when either grouped search direction incomplete; new execution inputs bound to file objects, template, party, account, period and group; stale results hidden and save rechecked; async template loads cancelled. New regression pending. Existing manual balances/adjustments retained for user review; prior-period autofill races and save in-flight edits still require review.

Manual funcional and acceptance protocol prepared; cases are not marked passed solely from synthetic CI. Representative anonymized ledgers and independent expected outputs, full production schema/RLS and real backup recovery remain release gates.

Motor and documentation regressions 50693129431 and 50693238374 passed; application log 152/152 Vitest and browser flow passed. Removed silent prior-balance autofill, scope-bound previous-balance lookup with cancellation, explicit copy only for complete finite balances; current closing FX never inherited. CI pending; direct manual input validation and representative acceptance still open.

Read-only production catalog inspection 2026-12-20: two active organizations, zero suspended organizations, zero unexpired unused invitations, no d002_/d005_ function-name collisions. Existing notification policies use recipient auth.uid() without active-group check; added restrictive RLS policy and exact-package fixture for active/suspended access. Existing production period insertion/update policies and privileged RPC compatibility still require review. No production writes. CI pending.

Prior balance regression 50693617836 passed. Added period identity immutability and open-only insertion, closed/evidenced deletion guard and revoked client delete/truncate. Conservative design prohibits renaming or changing dates even for empty periods; correction requires reviewed administrative workflow. Exact package CI pending; actual role policies and expected account completeness remain open.

Read-only production compatibility preflight recorded in docs/d005-production-preflight.md; 3 closed periods, 4 reconciliations including 1 without period. Preserve legacy evidence; no automated backfill. Full schema/recovery/acceptance still NO-GO.

Period identity regression 50693865955 passed. Extended exact-package fixture with synthetic historical null-period and approved closed-period records, pre/post header comparison and denied transition side-effect checks. Service-role readability only; actual historical authenticated read/export and existing signatures still require independent verification. CI pending. No production records copied or modified.

Added post-migration D005 synthetic pg_dump/pg_restore into separate database on the same disposable PG17 cluster, SHA256 archive and deterministic 13-table fingerprints, RLS/grants/triggers/RPC comparison and denied historical transition with no side effects. CI pending. Same-cluster synthetic recovery is not production backup, independent disaster recovery, real RPO/RTO or Supabase Auth/storage recovery.

Recovery run 50694360611 passed; logs verified 152/152 unit tests and synthetic consolidated database restore evidence. Added ESLint 9 flat config and inventory CI (findings reported, config errors fail), production dependency audit and prepublication decision. New CI pending. Static analysis findings are not waived; real backup, full schema and acceptance remain NO-GO.

## 2026-12-20 evidence update
Owner screenshot confirms daily physical backups (latest 06:01:36 UTC, dates Dec 13–20 visible); availability gate satisfied, independent real restore remains open. See d005-backup-availability.md. Run 50694656389 passed application and PostgreSQL; 152/152 tests; ESLint inventory 106 findings (61 errors, 45 warnings), not a clean lint gate. Rule counts parsed from logs: {"warning @typescript-eslint/no-unused-vars":34,"error @typescript-eslint/no-explicit-any":36,"error react/no-unescaped-entities":4,"error prefer-const":1,"warning jsx-a11y/alt-text":1,"warning react-hooks/exhaustive-deps":2,"error react-hooks/immutability":1}. Classify material risks and fix or document disposition before release. No production changes.

Regression 50694904669 passed. Corrected immutable group acceptance, rejection of reused/nonpending movements, removal of obsolete pending classifications, integer group/pair summary and separate movement count. Three unit regressions added; CI pending. Legacy summaries unchanged; saved/export views require further consistency review. Group tolerance residuals and server-side summary verification remain open.

Added group amount verification in database and reciprocal decision/group overlap triggers, with isolated rollback fixture. CI pending. This validates magnitude arithmetic and accepted movement status, not source authenticity, signed monetary tolerance, global duplicate decision uniqueness or full server summary verification. No production writes.

Grouped summary regression 50695237544 passed. Extended group amount trigger to reject incompatible signs/currencies, missing or nonfinite movements and inconsistent USD presence; added negative sign and currency fixtures. CI pending. Configured rule tolerance and persisted summary validation remain separate gates. No production changes.

Group amount regression 50695374527 passed. Consolidated save now replaces client summary with a database-derived summary before audit/commit; classified pending statuses counted as pending, groups counted once, separate movement counts. Historical rows not rewritten. Fixture verifies group totals; full RPC tampered-summary regression, odd unmatched counts and tolerance policy still need validation. Standalone D002 fixture intentionally unchanged; D005 exact package authoritative. CI pending.

Monetary compatibility regression 50695493115 passed. Added exact-package service-role save RPC test using two synthetic source hashes, three movements, one accepted group and forged client summary; asserts recalculated persisted counts/amounts, absence of forged fields, audit/source/group evidence, then rolls back fixture. CI pending; does not validate source Excel authenticity or complete accounting paper.

Runs 50695650101 and 50695783964 passed. Added transaction-level coverage invariant: individual matched rows must have one bilateral decision or accepted group, no duplicate/missing matches, compatible signs and currencies, USD tolerance <=0.01 for exact/valuation/group matches. Negative save fixture checks rollback. ARS tolerance still depends on selected template/rule; trusted configuration binding not yet implemented. Existing historical rows not rewritten. CI pending.

Scope frozen for MVP. Added fail-fast invalid tolerance/window validation and independent synthetic XLSX-to-paper acceptance (6 rows, one pair, one group, pending explained 25 ARS), plus nonzero grouped residual remains visible even when inside match tolerance. CI pending. Does not replace representative accounting acceptance, trusted server template binding or real recovery. Do not add unrelated features.

Run 50696501913 passed: 158/158, synthetic XLSX pilot, zero known production dependency vulnerabilities, recovery. Added server-side current template rule/tolerance verification for exact individual and accepted group matches with row lock, rule override negative case and atomic rollback. CI pending. Does not bind original execution template revision, validate all nonexact classification rules or independently prove source XLSX authenticity. Actual template columns/policies inspected read-only. No production writes.

Owner decision 2026-12-20: skip representative real Excel acceptance for development technical closure; actual accounting signoff remains unverified and deferred to controlled pilot. See d005-final-evidence.md for regression 50707113285 and live read-only structural compatibility results. Independent recovery and remaining parity remain NO-GO for publication; no new infrastructure authorized.
