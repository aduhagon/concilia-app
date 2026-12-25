import type { StatusPendiente } from "@/types"

export type OrigenPendiente = "compania" | "contraparte"
type CausaConcreta = Exclude<StatusPendiente, "arrastre" | "sin_clasificar">

// "Posterior por X" means X registered the document after the cutoff:
// the movement being classified belongs to the *other* ledger.
const causas: Record<OrigenPendiente, readonly CausaConcreta[]> = {
  compania: ["posterior_contraparte", "no_contraparte"],
  contraparte: ["pendiente_msu", "posterior_msu"],
}

export function causaPorOrigen(origen: unknown, causa: unknown): causa is CausaConcreta {
  return (origen === "compania" || origen === "contraparte") &&
    causas[origen].some(c => c === causa)
}

export function opcionesPendiente(origen: OrigenPendiente): readonly StatusPendiente[] {
  return [...causas[origen], "arrastre"]
}

export function clasificacionNuevaValida(origen: unknown, causa: unknown): causa is StatusPendiente {
  return causaPorOrigen(origen, causa) ||
    ((origen === "compania" || origen === "contraparte") && causa === "arrastre")
}

// Old combinations are distinguishable by their origin and persisted code.
// They are never reinterpreted, accepted for a new draft or used as votes.
export function posterioridadLegada(origen: unknown, causa: unknown): boolean {
  return (origen === "compania" && causa === "posterior_msu") ||
    (origen === "contraparte" && causa === "posterior_contraparte")
}

export function clasificacionGuardadaValida(origen: unknown, causa: unknown): boolean {
  return clasificacionNuevaValida(origen, causa) || posterioridadLegada(origen, causa)
}

export function causaPorAtajo(origen: OrigenPendiente, tecla: string): StatusPendiente | undefined {
  return tecla === "1" ? causas[origen][0] :
    tecla === "2" ? causas[origen][1] : tecla === "3" ? "arrastre" : undefined
}

// API boundary: reject contradictory classifications, not only browser selections.
export function movimientoGuardable(value: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false
  const m = value as Record<string, unknown>
  if (m.origen !== "compania" && m.origen !== "contraparte") return false
  const estado = m.estado_conciliacion
  if (clasificacionNuevaValida(m.origen, estado)) return true
  return ["conciliado", "conciliado_dif_ars", "conciliado_dif_real", "pendiente", "ajuste_propio", "tipo_no_clasificado", "sin_clasificar"].some(s => s === estado)
}

// Keep legacy and current rows in separate read-only groups even for the same code.
export function claveCategoriaGuardada(origen: unknown, causa: string): string {
  return posterioridadLegada(origen, causa) ? causa + "|legado" : causa
}

export function categoriaGuardada(clave: string): { causa: string; legada: boolean } {
  const legada = clave.endsWith("|legado")
  return {causa: legada ? clave.slice(0, -7) : clave, legada}
}
