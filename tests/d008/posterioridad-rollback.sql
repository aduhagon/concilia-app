-- Draft rollback. No historical data alterations.
BEGIN;
DROP TRIGGER IF EXISTS d008_validar_causa_nueva ON public.movimientos;
DROP FUNCTION IF EXISTS public.d008_validar_causa_nueva();
COMMIT;
