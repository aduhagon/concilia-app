-- Synthetic model, not a production migration.
CREATE TABLE approval_probe(id int PRIMARY KEY, preparer uuid NOT NULL, closer uuid NOT NULL, grupo_id uuid NOT NULL, estado text NOT NULL);
CREATE TABLE approval_evidence(id int PRIMARY KEY REFERENCES approval_probe, actor uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE approval_history(id int PRIMARY KEY REFERENCES approval_probe, actor uuid NOT NULL);
INSERT INTO approval_probe VALUES
(1,'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','cerrado_operativo'),
(2,'00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','cerrado_operativo'),
(3,'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','cerrado_operativo');
CREATE FUNCTION approve_probe(p_id int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r public.approval_probe%ROWTYPE; actor uuid := auth.uid();
BEGIN
 SELECT * INTO r FROM public.approval_probe WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR actor IS NULL OR public.get_mi_rol() IS NULL OR public.get_mi_rol() NOT IN ('admin','supervisor') OR r.grupo_id IS DISTINCT FROM public.get_mi_grupo_id() OR actor IN (r.preparer,r.closer) OR r.estado <> 'cerrado_operativo' THEN
 RAISE EXCEPTION 'Approval denied' USING ERRCODE='42501';
 END IF;
 UPDATE public.approval_probe SET estado='aprobado' WHERE id=p_id;
 INSERT INTO public.approval_evidence(id,actor) VALUES(p_id,actor);
 INSERT INTO public.approval_history VALUES(p_id,actor);
END $$;
REVOKE ALL ON FUNCTION approve_probe(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION approve_probe(int) TO authenticated;
-- Inject a duplicate history entry to force failure after state and evidence writes.
INSERT INTO approval_history VALUES(3,'00000000-0000-0000-0000-000000000001');
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
DO $$ BEGIN
 BEGIN PERFORM approve_probe(2); RAISE EXCEPTION 'Self approval accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM approve_probe(3); RAISE EXCEPTION 'Expected injected failure'; EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM approve_probe(1);
 BEGIN PERFORM approve_probe(1); RAISE EXCEPTION 'Duplicate approval accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT estado FROM approval_probe WHERE id=3) <> 'cerrado_operativo' OR EXISTS(SELECT 1 FROM approval_evidence WHERE id=3) THEN RAISE EXCEPTION 'Atomic rollback failed'; END IF;
 IF (SELECT estado FROM approval_probe WHERE id=1) <> 'aprobado' OR NOT EXISTS(SELECT 1 FROM approval_evidence WHERE id=1 AND actor='00000000-0000-0000-0000-000000000002') OR NOT EXISTS(SELECT 1 FROM approval_history WHERE id=1) THEN RAISE EXCEPTION 'Approval incomplete'; END IF;
END $$;
SELECT 'atomic approval model assertions passed' AS result;
