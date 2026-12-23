import type { StatusPendiente } from "@/types"

export type Origen = "compania" | "contraparte"
export type Causa = Exclude<StatusPendiente, "arrastre" | "sin_clasificar">
export type Patron = {
  origen: Origen
  tipo_original: string
  tipo_normalizado: string
  moneda: "ARS" | "USD"
  signo_ars: number
  signo_usd: number
}
export type Voto = Patron & { periodo: number; causa: string }
export type Sugerencia = { causa: Causa; periodos: number; confianza: number; explicacion: string }
export function causaCompatible(origen: string, causa: string): causa is Causa {
  return origen === "compania" ? causa === "posterior_msu" || causa === "no_contraparte"
    : origen === "contraparte" && (causa === "posterior_contraparte" || causa === "pendiente_msu")
}
export function clavePatron(p: Patron): string | null {
  if (!["compania","contraparte"].includes(p.origen) || !["ARS","USD"].includes(p.moneda)
    || !p.tipo_original?.trim() || !p.tipo_normalizado?.trim()
    || ![-1,0,1].includes(p.signo_ars) || ![-1,0,1].includes(p.signo_usd)
    || (p.signo_ars===0 && p.signo_usd===0)) return null
  return JSON.stringify([p.origen,p.tipo_original,p.tipo_normalizado,p.moneda,p.signo_ars,p.signo_usd])
}
/** Votes must originate from the authorized SQL projection; no learning from browser feedback. */
export function sugerirCausa(p: Patron, votos: readonly Voto[]): Sugerencia | null {
  const clave = clavePatron(p)
  if (!clave) return null
  const periodos = new Map<number, Set<string>>()
  for (const v of votos) {
    if (clavePatron(v) !== clave || !Number.isInteger(v.periodo)) continue
    const causas = periodos.get(v.periodo) ?? new Set<string>()
    causas.add(v.causa)
    periodos.set(v.periodo, causas)
  }
  if (periodos.size < 3) return null
  const unicas = new Set<string>()
  for (const causas of periodos.values()) {
    if (causas.size !== 1) return null
    for (const causa of causas) unicas.add(causa)
  }
  if (unicas.size !== 1) return null
  const causa = [...unicas][0]
  if (!causaCompatible(p.origen,causa)) return null
  return { causa, periodos: periodos.size, confianza: 100,
    explicacion: `${periodos.size} períodos aprobados coinciden para el mismo tipo, origen, moneda y signos. Coincidencia histórica, no garantía; requiere revisión humana.` }
}
