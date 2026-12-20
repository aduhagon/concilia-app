import type {
  PlantillaProveedor,
  MovimientoNorm,
  MovimientoResultado,
  ResultadoConciliacion,
  ReglaTipo,
  EstadoConciliacion,
} from "@/types"
import { construirClave } from "./constructor-clave"

// ============================================================
// MOTOR DE CONCILIACIÓN v3 — con nivel 4 agrupado
// ============================================================

export type DecisionMotor = {
  mov_compania_id_unico: string
  mov_contraparte_id_unico: string
  nivel_match: number
  criterio: string
  score_confianza: number
  clave_compania?: string
  clave_contraparte?: string
  candidatos_evaluados: number
  candidatos_descartados?: { id: string; motivo: string }[]
}

export type SugerenciaAgrupada = {
  id_unico: string
  tipo: "N_a_1" | "1_a_N"
  movs_lado_n: string[]
  mov_lado_1: string
  origen_n: "compania" | "contraparte"
  origen_1: "compania" | "contraparte"
  total_lado_n_ars: number
  total_lado_n_usd: number
  importe_lado_1_ars: number
  importe_lado_1_usd: number
  diferencia_ars: number
  diferencia_usd: number
  score_confianza: number
  regla_id?: string
}

export type ResultadoConciliacionConLog = ResultadoConciliacion & {
  decisiones: DecisionMotor[]
  sugerencias_agrupadas: SugerenciaAgrupada[]
}

export function conciliar(
  movimientos: MovimientoNorm[],
  plantilla: PlantillaProveedor
): ResultadoConciliacionConLog {
  const decisiones: DecisionMotor[] = []
  const sugerencias: SugerenciaAgrupada[] = []

  const plantillaOrdenada: PlantillaProveedor = {
    ...plantilla,
    reglas_tipos: [...plantilla.reglas_tipos].sort(
      (a, b) => (a.prioridad ?? 100) - (b.prioridad ?? 100)
    )
  }

  const clasificados = movimientos.map((m) => clasificar(m, plantillaOrdenada))

  for (const m of clasificados) {
    const regla = encontrarReglaPorId(plantillaOrdenada, m.regla_id)
    if (!regla || regla.metodo_match !== "clave") continue
    const constructor =
      m.origen === "compania" ? regla.clave_compania : regla.clave_contraparte
    m.clave_calculada = construirClave(m.raw, constructor)
  }

  const resultados: MovimientoResultado[] = clasificados.map((m) => ({
    ...m,
    estado: m.tipo_normalizado === "AJUSTE_PROPIO"
      ? ("ajuste_propio" as EstadoConciliacion)
      : m.tipo_normalizado === null
        ? ("tipo_no_clasificado" as EstadoConciliacion)
        : ("pendiente" as EstadoConciliacion),
    match_id: null,
  }))

  for (const regla of plantillaOrdenada.reglas_tipos) {
    const compania = resultados.filter(
      (r) => r.regla_id === regla.id && r.origen === "compania" && r.estado === "pendiente"
    )
    const contraparte = resultados.filter(
      (r) => r.regla_id === regla.id && r.origen === "contraparte" && r.estado === "pendiente"
    )

    // Tolerancia: usa el override de la regla si está definido, sino el global
    const tolerancia = regla.tolerancia_importe_override ?? plantillaOrdenada.config.tolerancia_importe

    if (regla.metodo_match === "clave") {
      matchPorClave(compania, contraparte, tolerancia, plantillaOrdenada.config.moneda_separada, decisiones)
    } else if (regla.metodo_match === "importe_fecha") {
      const ventana = regla.ventana_dias ?? plantillaOrdenada.config.ventana_dias_default
      matchPorImporteFecha(compania, contraparte, ventana, tolerancia, decisiones)
    }
  }

  // NIVEL 4 — Match agrupado
  for (const regla of plantillaOrdenada.reglas_tipos) {
    if (regla.metodo_match !== "importe_fecha") continue

    const pendCompania = resultados.filter(
      r => r.regla_id === regla.id && r.origen === "compania" && r.estado === "pendiente"
    )
    const pendContraparte = resultados.filter(
      r => r.regla_id === regla.id && r.origen === "contraparte" && r.estado === "pendiente"
    )

    const ventana = regla.ventana_dias ?? plantillaOrdenada.config.ventana_dias_default
    // También usa el override aquí
    const tolerancia = regla.tolerancia_importe_override ?? plantillaOrdenada.config.tolerancia_importe

    buscarAgrupados(pendCompania, pendContraparte, ventana, tolerancia, "compania", regla.id, sugerencias)
    buscarAgrupados(pendContraparte, pendCompania, ventana, tolerancia, "contraparte", regla.id, sugerencias)
  }

  const resumen = construirResumen(resultados)
  return { movimientos: resultados, resumen, decisiones, sugerencias_agrupadas: sugerencias }
}

function clasificar(m: MovimientoNorm, plantilla: PlantillaProveedor): MovimientoNorm {
  const tipoUp = m.tipo_original.toUpperCase().trim()

  if (m.origen === "compania") {
    const sinContraparte = plantilla.tipos_sin_contraparte_compania.map((s) => s.toUpperCase())
    if (sinContraparte.some((t) => tipoUp.startsWith(t))) {
      return { ...m, tipo_normalizado: "AJUSTE_PROPIO", regla_id: null }
    }
  } else {
    const sinContraparte = plantilla.tipos_sin_contraparte_externa.map((s) => s.toUpperCase())
    if (sinContraparte.some((t) => tipoUp.startsWith(t))) {
      return { ...m, tipo_normalizado: "AJUSTE_PROPIO", regla_id: null }
    }
  }

  for (const regla of plantilla.reglas_tipos) {
    const tiposPosibles = m.origen === "compania" ? regla.tipo_compania : regla.tipo_contraparte
    if (tiposPosibles.some((t) => tipoUp.startsWith(t.toUpperCase()))) {
      return { ...m, tipo_normalizado: regla.id, regla_id: regla.id }
    }
  }

  return { ...m, tipo_normalizado: null, regla_id: null }
}

function encontrarReglaPorId(p: PlantillaProveedor, id: string | null): ReglaTipo | null {
  if (!id) return null
  return p.reglas_tipos.find((r) => r.id === id) ?? null
}

// Amounts are signed after mapping/inversion. Never use absolute values to
// disguise opposing accounting entries. Unknown currency is not evidence of USD.
function compatibles(a: MovimientoResultado,b: MovimientoResultado): boolean {
  if (![a.importe_ars,a.importe_usd,b.importe_ars,b.importe_usd].every(Number.isFinite)) return false
  if (a.moneda && b.moneda && a.moneda!==b.moneda) return false
  const usdA=a.moneda==="USD" || a.importe_usd!==0
  const usdB=b.moneda==="USD" || b.importe_usd!==0
  if (usdA!==usdB) return false
  if ((a.moneda==="USD" && !a.importe_usd) || (b.moneda==="USD" && !b.importe_usd)) return false
  return !([ [a.importe_ars,b.importe_ars],[a.importe_usd,b.importe_usd] ].some(([x,y])=>x!==0 && y!==0 && Math.sign(x)!==Math.sign(y)))
}
function importesExactos(a: MovimientoResultado,b: MovimientoResultado,tol:number): boolean {
  return compatibles(a,b) && Math.abs(a.importe_ars-b.importe_ars)<=tol && Math.abs(a.importe_usd-b.importe_usd)<=0.01
}
function registrarPar(cmp:MovimientoResultado,cont:MovimientoResultado,estado:EstadoConciliacion,nivel:number,criterio:string,score:number,decisiones:DecisionMotor[],evaluados:number) {
  cmp.match_id=cont.id_unico;cont.match_id=cmp.id_unico
  cmp.estado=estado;cont.estado=estado
  cmp.diferencia_ars=cont.diferencia_ars=Math.abs(cmp.importe_ars)-Math.abs(cont.importe_ars)
  cmp.diferencia_usd=cont.diferencia_usd=Math.abs(cmp.importe_usd)-Math.abs(cont.importe_usd)
  decisiones.push({mov_compania_id_unico:cmp.id_unico,mov_contraparte_id_unico:cont.id_unico,nivel_match:nivel,criterio,score_confianza:score,clave_compania:cmp.clave_calculada??undefined,clave_contraparte:cont.clave_calculada??undefined,candidatos_evaluados:evaluados})
}
function matchPorClave(compania:MovimientoResultado[],contraparte:MovimientoResultado[],tolerancia:number,monedaSeparada:boolean,decisiones:DecisionMotor[]) {
  const index=(rows:MovimientoResultado[])=>{
    const result=new Map<string,MovimientoResultado[]>()
    for(const r of rows) if(r.clave_calculada){const list=result.get(r.clave_calculada)??[];list.push(r);result.set(r.clave_calculada,list)}
    return result
  }
  const left=index(compania),right=index(contraparte)
  for(const [key,ls] of left){
    const rs=right.get(key)??[]
    const candidates=(a:MovimientoResultado,others:MovimientoResultado[])=>others.filter(b=>compatibles(a,b))
    for(const a of ls){
      const possible=candidates(a,rs)
      const exact=possible.filter(b=>importesExactos(a,b,tolerancia))
      const choices=exact.length?exact:ls.length===1&&rs.length===1?possible:[]
      if(choices.length!==1)continue
      const b=choices[0]
      const reverse=candidates(b,ls)
      const reverseExact=reverse.filter(x=>importesExactos(x,b,tolerancia))
      const reverseChoices=reverseExact.length?reverseExact:ls.length===1&&rs.length===1?reverse:[]
      if(reverseChoices.length!==1||reverseChoices[0]!==a||a.match_id||b.match_id)continue
      const {estado}=compararImportes(a,b,tolerancia,monedaSeparada)
      registrarPar(a,b,estado,estado==="conciliado"?1:2,"clave",estado==="conciliado"?100:estado==="conciliado_dif_ars"?85:60,decisiones,possible.length)
    }
  }
}
function matchPorImporteFecha(compania:MovimientoResultado[],contraparte:MovimientoResultado[],ventanaDias:number,tolerancia:number,decisiones:DecisionMotor[]) {
  const distance=(a:MovimientoResultado,b:MovimientoResultado)=>a.fecha&&b.fecha?Math.abs(a.fecha.getTime()-b.fecha.getTime())/86400000:Infinity
  const nearest=(a:MovimientoResultado,others:MovimientoResultado[])=>{
    const eligible=others.filter(b=>importesExactos(a,b,tolerancia)&&Number.isFinite(distance(a,b))&&distance(a,b)<=ventanaDias)
    const best=Math.min(...eligible.map(b=>distance(a,b)))
    const ties=eligible.filter(b=>distance(a,b)===best)
    return {one:ties.length===1?ties[0]:null,count:eligible.length,dist:best}
  }
  for(const a of compania){
    const {one:b,count,dist}=nearest(a,contraparte)
    if(!b||nearest(b,compania).one!==a||a.match_id||b.match_id)continue
    registrarPar(a,b,"conciliado",3,"importe_fecha",Math.max(50,90-dist*5),decisiones,count)
  }
}

// ----------------------------------------------------------------
// Nivel 4 — Match agrupado (N-a-1 o 1-a-N)
// ----------------------------------------------------------------

const MAX_TAMANO_GRUPO = 5
const MAX_GRUPOS_POR_REGLA = 30
// Presupuesto de nodos por búsqueda combinatoria. Evita que el backtracking
// se cuelgue en cuentas grandes cuando ningún subconjunto suma al objetivo
// (la poda "suma > objetivo" no dispara y la búsqueda explota). Al agotarse,
// se aborta y se devuelve el mejor resultado hallado (posiblemente ninguno).
const MAX_NODOS_COMBINACION = 20000

function buscarAgrupados(
  ladoN: MovimientoResultado[],
  ladoUno: MovimientoResultado[],
  ventanaDias: number,
  tolerancia: number,
  origenN: "compania" | "contraparte",
  reglaId: string,
  sugerencias: SugerenciaAgrupada[]
) {
  if (ladoN.length < 2 || ladoUno.length === 0) return
  if (ladoN.length > 25) return

  const sugerenciasReglaPrevias = sugerencias.filter(s => s.regla_id === reglaId).length
  const movsUsados = new Set<string>()
  let sugerenciasGeneradas = 0

  for (const movUno of ladoUno) {
    if (sugerenciasGeneradas + sugerenciasReglaPrevias >= MAX_GRUPOS_POR_REGLA) break

    const importeObjetivo = Math.abs(movUno.importe_ars) || Math.abs(movUno.importe_usd)
    if (importeObjetivo < 0.01) continue

    const candidatos = ladoN.filter(m => {
      if (movsUsados.has(m.id_unico)) return false
      const imp = Math.abs(m.importe_ars) || Math.abs(m.importe_usd)
      if (imp >= importeObjetivo + tolerancia) return false
      if (imp < 0.01) return false
      if (movUno.fecha && m.fecha) {
        const dias = Math.abs((movUno.fecha.getTime() - m.fecha.getTime()) / 86400000)
        if (dias > ventanaDias * 3) return false
      }
      return true
    })

    if (candidatos.length < 2) continue

    const combo = buscarCombinacionSuma(candidatos, importeObjetivo, tolerancia, MAX_TAMANO_GRUPO)
    if (!combo || combo.length < 2) continue

    const totalArs = combo.reduce((a, m) => a + Math.abs(m.importe_ars), 0)
    const totalUsd = combo.reduce((a, m) => a + Math.abs(m.importe_usd), 0)
    const importeUnoArs = Math.abs(movUno.importe_ars)
    const importeUnoUsd = Math.abs(movUno.importe_usd)

    sugerencias.push({
      id_unico: `sugAgr_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
      tipo: origenN === "compania" ? "N_a_1" : "1_a_N",
      movs_lado_n: combo.map(m => m.id_unico),
      mov_lado_1: movUno.id_unico,
      origen_n: origenN,
      origen_1: origenN === "compania" ? "contraparte" : "compania",
      total_lado_n_ars: totalArs,
      total_lado_n_usd: totalUsd,
      importe_lado_1_ars: importeUnoArs,
      importe_lado_1_usd: importeUnoUsd,
      diferencia_ars: totalArs - importeUnoArs,
      diferencia_usd: totalUsd - importeUnoUsd,
      score_confianza: calcularScoreAgrupado(combo.length, totalArs, importeUnoArs, tolerancia),
      regla_id: reglaId,
    })

    for (const m of combo) movsUsados.add(m.id_unico)
    movsUsados.add(movUno.id_unico)
    sugerenciasGeneradas++
  }
}

function buscarCombinacionSuma(
  items: MovimientoResultado[],
  objetivo: number,
  tolerancia: number,
  maxItems: number
): MovimientoResultado[] | null {
  const ordenados = [...items].sort((a, b) => {
    const ia = Math.abs(a.importe_ars) || Math.abs(a.importe_usd)
    const ib = Math.abs(b.importe_ars) || Math.abs(b.importe_usd)
    return ib - ia
  })

  let mejor: MovimientoResultado[] | null = null
  let mejorDif = Infinity
  let nodos = 0
  let abortado = false

  function backtrack(idx: number, sumaActual: number, seleccionados: MovimientoResultado[]) {
    // Presupuesto de nodos: si se agota, aborta la rama y toda la búsqueda.
    if (nodos++ >= MAX_NODOS_COMBINACION) {
      abortado = true
      return
    }

    const dif = Math.abs(sumaActual - objetivo)
    if (dif <= tolerancia && seleccionados.length >= 2) {
      if (dif < mejorDif) {
        mejor = [...seleccionados]
        mejorDif = dif
      }
    }

    if (seleccionados.length >= maxItems) return
    if (sumaActual > objetivo + tolerancia) return
    if (idx >= ordenados.length) return
    if (mejorDif === 0) return
    if (abortado) return

    const m = ordenados[idx]
    const imp = Math.abs(m.importe_ars) || Math.abs(m.importe_usd)
    seleccionados.push(m)
    backtrack(idx + 1, sumaActual + imp, seleccionados)
    seleccionados.pop()

    if (abortado) return
    backtrack(idx + 1, sumaActual, seleccionados)
  }

  backtrack(0, 0, [])
  return mejor
}

function calcularScoreAgrupado(
  cantItems: number,
  total: number,
  objetivo: number,
  tolerancia: number
): number {
  const difRelativa = Math.abs(total - objetivo) / Math.max(objetivo, 1)
  const baseScore = 75
  const penalizacionTamano = Math.min((cantItems - 2) * 3, 15)
  const penalizacionDif = Math.min(difRelativa * 100, 20)
  return Math.max(50, baseScore - penalizacionTamano - penalizacionDif)
}

function compararImportes(
  cmp: MovimientoResultado,
  cont: MovimientoResultado,
  tolerancia: number,
  monedaSeparada: boolean
): { estado: EstadoConciliacion; dif_ars: number; dif_usd: number } {
  const arsCmp = Math.abs(cmp.importe_ars)
  const arsCont = Math.abs(cont.importe_ars)
  const usdCmp = Math.abs(cmp.importe_usd)
  const usdCont = Math.abs(cont.importe_usd)

  const dif_ars = arsCmp - arsCont
  const dif_usd = usdCmp - usdCont

  const arsOk = Math.abs(dif_ars) <= tolerancia
  const usdOk = usdCmp > 0 && usdCont > 0 && Math.abs(dif_usd) <= 0.01

  if (cmp.moneda === "USD" || cont.moneda === "USD") {
    if (usdOk && arsOk) return { estado: "conciliado", dif_ars, dif_usd }
    if (usdOk) return { estado: "conciliado_dif_ars", dif_ars, dif_usd }
    return { estado: "conciliado_dif_real", dif_ars, dif_usd }
  }

  if (arsOk && Math.abs(dif_usd) <= 0.01) return { estado: "conciliado", dif_ars, dif_usd }
  return { estado: "conciliado_dif_real", dif_ars, dif_usd }
}

function construirResumen(movs: MovimientoResultado[]): ResultadoConciliacion["resumen"] {
  const compania = movs.filter((m) => m.origen === "compania")
  const contraparte = movs.filter((m) => m.origen === "contraparte")

  const tiposNoClasifCmp = Array.from(
    new Set(compania.filter((m) => m.estado === "tipo_no_clasificado").map((m) => m.tipo_original))
  )
  const tiposNoClasifCont = Array.from(
    new Set(contraparte.filter((m) => m.estado === "tipo_no_clasificado").map((m) => m.tipo_original))
  )

  const saldoCompania = compania.reduce((acc, m) => acc + (m.importe_ars || 0), 0)
  const saldoContraparte = contraparte.reduce((acc, m) => acc + (m.importe_ars || 0), 0)

  return {
    total_compania: compania.length,
    total_contraparte: contraparte.length,
    conciliados: movs.filter((m) => m.estado === "conciliado").length / 2,
    conciliados_dif_ars: movs.filter((m) => m.estado === "conciliado_dif_ars").length / 2,
    conciliados_dif_real: movs.filter((m) => m.estado === "conciliado_dif_real").length / 2,
    pendientes_compania: compania.filter((m) => m.estado === "pendiente").length,
    pendientes_contraparte: contraparte.filter((m) => m.estado === "pendiente").length,
    ajustes_propios: movs.filter((m) => m.estado === "ajuste_propio").length,
    tipos_no_clasificados_compania: tiposNoClasifCmp,
    tipos_no_clasificados_contraparte: tiposNoClasifCont,
    saldo_compania_ars: saldoCompania,
    saldo_contraparte_ars: saldoContraparte,
    diferencia_final_ars: saldoCompania - saldoContraparte,
  }
}

export function asignarIds<T extends { id_unico?: string }>(items: T[]): (T & { id_unico: string })[] {
  return items.map((item, idx) => ({
    ...item,
    id_unico: item.id_unico ?? `m_${idx}_${Math.random().toString(36).slice(2, 8)}`,
  }))
}
