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
