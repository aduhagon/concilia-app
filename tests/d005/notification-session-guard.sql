-- Candidate after consolidated D005 package.
BEGIN;
CREATE POLICY d005_notification_active_session ON public.notificaciones AS RESTRICTIVE FOR ALL TO authenticated
USING (public.get_mi_grupo_id() IS NOT NULL AND usuario_id=auth.uid())
WITH CHECK (public.get_mi_grupo_id() IS NOT NULL AND usuario_id=auth.uid());
COMMIT;
