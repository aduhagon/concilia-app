# D006 — Security stabilization
Baseline: production main d1f1a0531caefa2dcd5d6f18dbbaa57226f5144b. Review 2026-12-22. No production writes authorized.
## Evidence
Production catalog review: 17 public SECURITY DEFINER functions executable by authenticated; all 17 deny anon. This is not a penetration test. Existing SELECT policies for contrapartes, conciliaciones and reclamos permit group-wide reads, so narrower RPC role checks alone would not establish role isolation.
## Findings and acceptance
| RPC | Observation | Acceptance |
|---|---|---|
| cerrar_periodo | admin/supervisor and own group; helper excludes inactive group/user but not first login | verify first-login policy and deny foreign period |
| d005_lock_group_enabled | authenticated caller must belong to group and be active | verify direct invocation and lock scope |
| d005_puede_invitar | actor identity and role checked; group active not explicit | deny suspended group and first login |
| es_super_admin | membership lookup | verify revocation and lifecycle independently of tenant role |
| escalar_reclamos_vencidos | active actor and role, group active not explicit | deny suspended group, test own group only |
| get_avance_periodo | group scoped | foreign period returns no data |
| get_cuentas_operativo | accepts another same-group user ID | establish intended assignment visibility before restricting |
| get_cuentas_supervision | group scoped, no explicit supervisor role | compare UI and direct table permissions before restricting |
| get_mi_grupo_id / get_mi_rol | active user and group | verify first-login semantics |
| get_reclamos_activos | group scoped | verify intended role visibility and related record group consistency |
| listar_admins_grupo / listar_clientes | super-admin gate | deny tenant roles; review invitation token exposure |
| obtener_ultima_conciliacion_vigente | counterparty group gate | verify account and historical row scope |
| onboarding_cliente | super-admin gate | deny tenant roles |
| set_grupo_activo / set_usuario_activo | super-admin gate; locking | verify suspension and last-admin protection |
## Test matrix
Use disposable fixtures: anonymous, operator A/B same group, supervisor, tenant admin, second tenant, inactive user, suspended group, first-login user, super-admin and revoked super-admin. Check RPC and direct REST/table access separately. No production mutation. Distinguish intended group-wide reads from defects; no blanket privilege revocation. Preserve historical records and current D005 behavior until requirements verified.
## Gates
Review application call sites and existing tests; execute negative and positive regression; document results; no main merge or production deployment without separate approval. Real Excel acceptance and real restore remain deferred from D005. No additional infrastructure.
