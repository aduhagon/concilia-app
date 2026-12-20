# D005 — Prepublication decision
Candidate baseline: 607c049b7e47ca13c249065657d0783fa0430977
Decision: NO-GO for production; development only.
Verified workflow 50694360611: application and PostgreSQL passed; 152/152 unit tests; synthetic legacy null/closed-period evidence preserved; exact consolidated backup restored to a separate database on the same ephemeral PG17 cluster with matching table digests, policies, grants, triggers and denied transition. This does not demonstrate disaster recovery from a real Supabase backup.
## Remaining mandatory gates
- Confirm exact final SHA and complete regression; audit locked production dependencies.
- Review static analysis inventory; resolve or explicitly accept material findings.
- Full actual schema, constraints, RLS and all privileged RPC compatibility; historical authenticated read/export; closed-period account completeness policy.
- Verify real backup availability and restore independently, without overwriting production. Record RPO/RTO and evidence. No paid infrastructure authorized.
- Obtain representative anonymized accounting workbooks and independently expected output; execute acceptance protocol. No customer files in repository.
- Document cutover, rollback compatibility, migration registry and explicit publication authorization.
No automatic legacy data remediation; preserve originals.

## 2026-12-20 evidence update
Owner screenshot confirms daily physical backups (latest 06:01:36 UTC, dates Dec 13–20 visible); availability gate satisfied, independent real restore remains open. See d005-backup-availability.md. Run 50694656389 passed application and PostgreSQL; 152/152 tests; ESLint inventory 106 findings (61 errors, 45 warnings), not a clean lint gate. Rule counts parsed from logs: {"warning @typescript-eslint/no-unused-vars":34,"error @typescript-eslint/no-explicit-any":36,"error react/no-unescaped-entities":4,"error prefer-const":1,"warning jsx-a11y/alt-text":1,"warning react-hooks/exhaustive-deps":2,"error react-hooks/immutability":1}. Classify material risks and fix or document disposition before release. No production changes.

## Latest validated baseline
Commit a1a51c42e9691f6ce4b3b7d1a79bbd9d5306368d; run 50696501913, 158/158, 0 production dependency vulnerabilities, 105 lint findings (60 errors/45 warnings); six-row synthetic workbook pilot residual zero; recovery passed. Subsequent authorized tolerance candidate requires CI. NO-GO remains pending full actual compatibility, representative accounting acceptance and real restoration.
