# D002 — Security acceptance gates
Status: development only; not approved for release.
Baseline: 0dc8d8d09a9820a32c47305a3bec304681fdf826
Isolation: 3e8d3491d93b46f85750f5ce66c37a6cc0743928
PostgreSQL smoke workflow: 4d0889dd1b5d96f0fd236f0ef99c61d609fcc5e3
Initial run: 50492567661 (in progress at inspection).
Vercel branch deployment count at inspection: 0.
Production backup and restore: not verified.

## Required negative and positive tests
- S01: active operative cannot change own role or another user's role; authorized admin can manage permitted users.
- S02: inactive users cannot read or mutate group records.
- S03: group A cannot read or mutate group B, including via privileged RPC.
- S04: approval requires supervisor/admin distinct from preparer and closer; authorized approval succeeds.
- S05: approved records and child evidence cannot be edited directly; authorized reopening is audited.
- S06: signature actor is derived from authenticated identity; client cannot assert password verification.
- S07: audit actor and timestamp are server-derived; history cannot be altered by clients.
- S08: failure at any step of save or approval rolls back all related changes.
- S09: concurrent approval/reopening cannot produce inconsistent state.
- S10: historical data preserved; backup recovery verified separately.

## Release gates
No production credentials in CI. No production migration, merge, or deployment.
Synthetic fixture tests do not establish full Supabase integration compatibility.
Acceptance is limited to the evidence below; production release remains blocked.

## 2026-12-19 follow-up
- Workflow 50536464865 on 5e052b5: PostgreSQL 17 and application jobs successful, including concurrent duplicate save model.
- Read-only production catalog inspection confirmed the ten relevant table names, transition columns, state constraint and signature type constraint. No business rows or writes used.
- Candidate guard now rejects direct protected-state inserts/updates and freezes evidence at operational closure as well as approval. Negative regression added; CI result pending.
- Full-schema transactional save, end-to-end UI and backup restore evidence remain release blockers.

## 2026-12-20 acceptance evidence
- Tested revision: `1c058935b7eee8313c4b90d329b58cd0ad1a35b2`; [workflow 50564512941](https://github.com/aduhagon/concilia-app/actions/runs/50564512941), both jobs completed successfully.
- PostgreSQL job 156022334495: identity RLS, approval, immutability, transition, save, concurrent full-table candidates, joint schema-shape integration and synthetic backup restore all passed.
- Application job 156022334776: build, typecheck, unit regression and Chromium against isolated HTTP/SQL fixture passed.
- These are synthetic tests, not a live Supabase end-to-end acceptance or production restore. SQL candidates remain under tests/d002; deployment requires a separately reviewed migration and rollback plan.
- Production backup inventory and latest successful timestamp cannot be verified with available connector actions. See https://supabase.com/docs/guides/platform/backups (updated 2026-11-12) and project dashboard Database > Backups. No restore, export of business data, or paid resource authorized. Storage objects are not included in database backups; verify separately if used.
- Decision: NO-GO for production; pause pending direct backup evidence and explicit release review. Do not repeat passing CI solely to check unchanged code.
