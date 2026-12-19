-- Isolated model; not a production migration.
CREATE FUNCTION guard_approved_probe() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF OLD.estado='aprobado' THEN RAISE EXCEPTION 'Approved record immutable' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER approved_guard BEFORE UPDATE OR DELETE ON approval_probe FOR EACH ROW EXECUTE FUNCTION guard_approved_probe();
CREATE TABLE evidence_probe(id int PRIMARY KEY, conciliacion_id int NOT NULL REFERENCES approval_probe, payload text);
INSERT INTO evidence_probe VALUES(1,1,'approved evidence'),(2,2,'open evidence');
CREATE FUNCTION guard_evidence_probe() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE parent_id int; parent_state text;
BEGIN
 FOR parent_id IN SELECT DISTINCT x FROM unnest(ARRAY[
 CASE WHEN TG_OP <> 'INSERT' THEN OLD.conciliacion_id END,
 CASE WHEN TG_OP <> 'DELETE' THEN NEW.conciliacion_id END
 ]) AS t(x) WHERE x IS NOT NULL ORDER BY x LOOP
 SELECT estado INTO parent_state FROM public.approval_probe WHERE id=parent_id FOR UPDATE;
 IF parent_state='aprobado' THEN RAISE EXCEPTION 'Approved evidence immutable' USING ERRCODE='42501'; END IF;
 END LOOP;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER evidence_guard BEFORE INSERT OR UPDATE OR DELETE ON evidence_probe FOR EACH ROW EXECUTE FUNCTION guard_evidence_probe();
DO $$ BEGIN
 BEGIN UPDATE approval_probe SET estado='reabierto' WHERE id=1; RAISE EXCEPTION 'Approved header changed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM approval_probe WHERE id=1; RAISE EXCEPTION 'Approved header deleted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE evidence_probe SET payload='changed' WHERE id=1; RAISE EXCEPTION 'Approved evidence changed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN DELETE FROM evidence_probe WHERE id=1; RAISE EXCEPTION 'Approved evidence deleted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN INSERT INTO evidence_probe VALUES(3,1,'late'); RAISE EXCEPTION 'Late evidence accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE evidence_probe SET conciliacion_id=1 WHERE id=2; RAISE EXCEPTION 'Evidence moved into approved record'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN UPDATE evidence_probe SET conciliacion_id=2 WHERE id=1; RAISE EXCEPTION 'Evidence moved out of approved record'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE evidence_probe SET payload='legitimate edit' WHERE id=2;
 IF NOT FOUND THEN RAISE EXCEPTION 'Open evidence update failed'; END IF;
END $$;
SELECT 'approved guard assertions passed' AS result;
