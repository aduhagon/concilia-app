-- Actual SELECT policy predicates, catalog-derived, disposable fixture only.
ALTER TABLE public.archivos_fuente ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.archivos_fuente TO authenticated;
CREATE POLICY archivos_fuente_select ON public.archivos_fuente FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = archivos_fuente.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.conciliacion_historial ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.conciliacion_historial TO authenticated;
CREATE POLICY conc_historial_select ON public.conciliacion_historial FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = conciliacion_historial.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.conciliaciones ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.conciliaciones TO authenticated;
CREATE POLICY conciliaciones_select ON public.conciliaciones FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM contrapartes c
  WHERE ((c.id = conciliaciones.contraparte_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.contrapartes ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.contrapartes TO authenticated;
CREATE POLICY contrapartes_select ON public.contrapartes FOR SELECT TO authenticated USING ((grupo_id = get_mi_grupo_id()));
ALTER TABLE public.firmas_conciliacion ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.firmas_conciliacion TO authenticated;
CREATE POLICY firmas_select ON public.firmas_conciliacion FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = firmas_conciliacion.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.matches_agrupados ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.matches_agrupados TO authenticated;
CREATE POLICY matches_select ON public.matches_agrupados FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = matches_agrupados.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.motor_decisiones ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.motor_decisiones TO authenticated;
CREATE POLICY motor_decisiones_select ON public.motor_decisiones FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = motor_decisiones.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
ALTER TABLE public.movimientos ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.movimientos TO authenticated;
CREATE POLICY movimientos_select ON public.movimientos FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (conciliaciones con
     JOIN contrapartes c ON ((c.id = con.contraparte_id)))
  WHERE ((con.id = movimientos.conciliacion_id) AND (c.grupo_id = get_mi_grupo_id())))));
