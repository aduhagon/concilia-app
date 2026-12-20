-- Candidate only. Admin onboarding must remain a separate trusted path.
BEGIN;
CREATE FUNCTION public.d005_puede_invitar(p_grupo uuid,p_rol text,p_creador uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM public.usuarios u WHERE u.id=p_creador AND u.id=auth.uid()
 AND u.grupo_id=p_grupo AND u.activo IS TRUE AND u.primer_login IS FALSE
 AND ((u.rol='supervisor' AND p_rol='operativo') OR (u.rol='admin' AND p_rol IN ('operativo','supervisor'))))
$$;
REVOKE ALL ON FUNCTION public.d005_puede_invitar(uuid,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.d005_puede_invitar(uuid,text,uuid) TO authenticated;
DROP POLICY invitaciones_insert ON public.invitaciones;
CREATE POLICY invitaciones_insert ON public.invitaciones FOR INSERT TO authenticated
WITH CHECK(public.d005_puede_invitar(grupo_id,rol,creado_por) AND usado IS FALSE AND expira_at>now() AND expira_at<=now()+interval '49 hours' AND token ~ '^[0-9a-f]{64}$');
DROP POLICY invitaciones_update ON public.invitaciones;
CREATE POLICY invitaciones_update ON public.invitaciones FOR UPDATE TO authenticated
USING(public.d005_puede_invitar(grupo_id,rol,auth.uid()) AND usado IS FALSE)
WITH CHECK(public.d005_puede_invitar(grupo_id,rol,auth.uid()) AND usado IS TRUE);
REVOKE UPDATE,DELETE,TRUNCATE ON public.invitaciones FROM PUBLIC,anon,authenticated;
GRANT UPDATE(usado) ON public.invitaciones TO authenticated;
CREATE FUNCTION public.d005_validar_claim_invitacion() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF OLD.usado IS FALSE AND NEW.usado IS TRUE AND current_user='service_role' THEN
  IF NOT EXISTS(SELECT 1 FROM public.usuarios u WHERE u.id=OLD.creado_por AND u.grupo_id=OLD.grupo_id AND u.activo IS TRUE AND u.primer_login IS FALSE AND ((u.rol='supervisor' AND OLD.rol='operativo') OR (u.rol='admin' AND OLD.rol IN ('operativo','supervisor')))) THEN
   RAISE EXCEPTION 'Invitation issuer no longer authorized' USING ERRCODE='42501';
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER d005_validar_claim_invitacion BEFORE UPDATE OF usado ON public.invitaciones FOR EACH ROW EXECUTE FUNCTION public.d005_validar_claim_invitacion();
COMMIT;
