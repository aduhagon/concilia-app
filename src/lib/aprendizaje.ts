import type { StatusPendiente } from "@/types"
import { causaPorOrigen, posterioridadLegada } from "./clasificacion-pendientes.ts"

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
  return causaPorOrigen(origen, causa)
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
    // Legacy evidence is ambiguous, never an independent vote for a new cause.
    if (posterioridadLegada(v.origen, v.causa)) return null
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

export type DiagnosticoMemoria = { votos:number; periodos:number; patrones:number; maduros:number; conflictos:number; insuficientes:number }
export function diagnosticarMemoria(votos:readonly Voto[]):DiagnosticoMemoria {
  const patrones=new Map<string,Voto[]>(), periodos=new Set<number>()
  for(const v of votos){
    const k=clavePatron(v)
    if(!k||!Number.isInteger(v.periodo))continue
    periodos.add(v.periodo)
    const lista=patrones.get(k)??[];lista.push(v);patrones.set(k,lista)
  }
  let maduros=0,conflictos=0,insuficientes=0
  for(const lista of patrones.values()){
    if(sugerirCausa(lista[0],lista))maduros++
    else if(new Set(lista.map(v=>v.causa)).size!==1||!causaCompatible(lista[0].origen,lista[0].causa))conflictos++
    else insuficientes++
  }
  return {votos:votos.length,periodos:periodos.size,patrones:patrones.size,maduros,conflictos,insuficientes}
}
export const VERSION_APRENDIZAJE="D008.1"
export function leerPatron(value:unknown):Patron|null{
  if(!value||typeof value!=="object"||Array.isArray(value))return null
  const v=value as Record<string,unknown>
  if(typeof v.tipo_original!=="string"||typeof v.tipo_normalizado!=="string"||
     v.tipo_original.length>256||v.tipo_normalizado.length>256||
     typeof v.signo_ars!=="number"||typeof v.signo_usd!=="number"||
     (v.origen!=="compania"&&v.origen!=="contraparte")||(v.moneda!=="ARS"&&v.moneda!=="USD"))return null
  const p:Patron={origen:v.origen,tipo_original:v.tipo_original,tipo_normalizado:v.tipo_normalizado,moneda:v.moneda,signo_ars:v.signo_ars,signo_usd:v.signo_usd}
  return clavePatron(p)?p:null
}
