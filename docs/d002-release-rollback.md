# D002 — Release and rollback runbook (draft)
Status: NO-GO; development only. No production changes authorized.
Baseline main: 0dc8d8d09a9820a32c47305a3bec304681fdf826.
Candidate at preparation: b87da28307cb832e41445ff9791a618004634990.
Evidence: regression 50625058392 success; local Auth/PostgREST run 50625058376 test step success, final cleanup pending at inspection.
## Gate 1 — Before any production change
- Verify exact candidate SHA, current main, deployment and database migration history; stop on drift.
- Resolve outstanding D001 security findings (including privileged RPC scope and vulnerable dependencies); do not equate passing fixture tests with complete coverage.
- Review actual production policies, grants, functions, triggers and client write paths; prepare versioned forward and compensating migrations with explicit ordering. Current SQL candidates under tests/d002 are NOT production migration files.
- Validate full schema and real Auth/PostgREST together in isolated infrastructure; local Auth test covers only identity and audit subset.
- Verify recent production backup timestamp, retention and restore target; restore to independent authorized environment, compare counts, evidence hashes and privileges. Never restore over production merely to test. Record RPO/RTO; verify storage separately if applicable.
- Obtain explicit approval for migration, merge and deployment, and any paid infrastructure. Define maintenance window and responsible approver.
## Gate 2 — Rehearsal (nonproduction)
- Capture original definitions/grants and baseline counts; test forward and compensating SQL against a representative copy.
- Test old/new application compatibility with both database versions. Determine deployment order; if incompatible, stop writes during coordinated cutover.
- Validate sign-in, import, save, close, approval, reopen, independent actor, denied direct writes, cross-group isolation, duplicate requests and historical evidence.
- Test reversion with newly created records; never discard valid post-cutover transactions.
## Gate 3 — Authorized cutover only
- Freeze writes, capture fresh recoverable backup and inventory; record timestamp and SHA.
- Apply reviewed migration with stop-on-error and transaction boundaries where supported. Check schema and grants; stop on discrepancy.
- Deploy exact approved revision and check health, logs, negative security tests and controlled smoke test; reopen writes only after acceptance.
## Rollback decision
Trigger: failed migration, unavailable login/save, incorrect balances, unauthorized access, missing evidence, or unacceptable error rate.
- Stop writes and preserve incident evidence; record affected transactions and time.
- Revert application to prior deployment only if compatible with actual database schema.
- Apply rehearsed compensating migration only with explicit approval and without deleting newly valid records or weakening security silently. If unsafe, maintain write freeze and use recovery plan.
- Restore to separate environment first; production recovery requires explicit authorization and reconciliation of post-backup changes.
- Validate historical signatures, counts, hashes, roles, login and reconciliation; record incident and reopening approval.
## Evidence record
Date/time | reviewer | candidate SHA | migration SHA | backup ID/time | restore target/result | RPO/RTO | checks | decision | approver.
No credentials or commercial records in GitHub.
