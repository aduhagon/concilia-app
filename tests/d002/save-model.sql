-- Synthetic transactional save model. Not a production migration.
CREATE SCHEMA d002_save;
CREATE TABLE d002_save.header(id uuid PRIMARY KEY, actor uuid NOT NULL);
CREATE TABLE d002_save.evidence(
 id uuid REFERENCES d002_save.header(id), kind text NOT NULL,
 local_id text NOT NULL, payload jsonb NOT NULL,
 PRIMARY KEY(id,kind,local_id), CHECK(kind IN ('movimiento','archivo','agrupacion','decision','auditoria')),
 CHECK(payload <> '{"fail":true}'::jsonb)
);
CREATE FUNCTION d002_save.save(p_id uuid,p_actor uuid,p_rows jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $save$
BEGIN
 IF jsonb_typeof(p_rows) IS DISTINCT FROM 'array' OR p_actor IS NULL OR p_id IS NULL THEN
  RAISE EXCEPTION 'Invalid save payload' USING ERRCODE='22023';
 END IF;
 INSERT INTO d002_save.header VALUES(p_id,p_actor);
 INSERT INTO d002_save.evidence(id,kind,local_id,payload)
 SELECT p_id,r.kind,r.local_id,r.payload
 FROM jsonb_to_recordset(p_rows) AS r(kind text,local_id text,payload jsonb);
 INSERT INTO d002_save.evidence VALUES(p_id,'auditoria','created',jsonb_build_object('actor',p_actor));
 RETURN p_id;
END $save$;
REVOKE ALL ON FUNCTION d002_save.save(uuid,uuid,jsonb) FROM PUBLIC;
DO $test$
DECLARE p uuid := '10000000-0000-0000-0000-000000000001';
 a uuid := '20000000-0000-0000-0000-000000000001';
 k text;
BEGIN
 FOREACH k IN ARRAY ARRAY['movimiento','archivo','agrupacion','decision'] LOOP
  BEGIN
   PERFORM d002_save.save(p,a,jsonb_build_array(
    jsonb_build_object('kind','movimiento','local_id','valid','payload','{}'::jsonb),
    jsonb_build_object('kind',k,'local_id','bad','payload','{"fail":true}'::jsonb)));
   RAISE EXCEPTION 'Expected failure in %',k;
  EXCEPTION WHEN check_violation THEN NULL; END;
  IF EXISTS(SELECT 1 FROM d002_save.header WHERE id=p) OR EXISTS(SELECT 1 FROM d002_save.evidence WHERE id=p) THEN
   RAISE EXCEPTION 'Partial save in %',k;
  END IF;
 END LOOP;
 BEGIN
  PERFORM d002_save.save(p,a,'[{"kind":"movimiento","local_id":"dup","payload":{}},{"kind":"movimiento","local_id":"dup","payload":{}}]'::jsonb);
  RAISE EXCEPTION 'Duplicate movement accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 IF EXISTS(SELECT 1 FROM d002_save.header WHERE id=p) THEN RAISE EXCEPTION 'Duplicate rollback failed'; END IF;
 PERFORM d002_save.save(p,a,(
  SELECT jsonb_agg(jsonb_build_object('kind','decision','local_id',i::text,'payload','{}'::jsonb)) FROM generate_series(1,501) i
 ) || '[{"kind":"movimiento","local_id":"m1","payload":{}},{"kind":"archivo","local_id":"a1","payload":{}},{"kind":"agrupacion","local_id":"g1","payload":{}}]'::jsonb);
 IF (SELECT count(*) FROM d002_save.evidence WHERE id=p)<>505 OR
    (SELECT count(*) FROM d002_save.evidence WHERE id=p AND kind='decision')<>501 THEN
  RAISE EXCEPTION 'Evidence truncated';
 END IF;
 BEGIN
  PERFORM d002_save.save(p,a,'[]'::jsonb);
  RAISE EXCEPTION 'Duplicate header accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 IF (SELECT count(*) FROM d002_save.evidence WHERE id=p)<>505 THEN RAISE EXCEPTION 'Duplicate request altered prior evidence'; END IF;
END $test$;
SELECT 'atomic save model assertions passed' AS result;
