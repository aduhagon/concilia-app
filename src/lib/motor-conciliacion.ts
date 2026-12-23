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
  evidencia?: { regla_id: string | null; tolerancia_ars: number; tolerancia_usd: number; ventana_dias: number | null; distancia_dias: number | null; unicidad_reciproca: boolean }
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
  // Invalid configuration must not silently fall back to a permissive comparison.
  for (const regla of plantilla.reglas_tipos) {
    const tol=regla.tolerancia_importe_override ?? plantilla.config.tolerancia_importe
    if (!Number.isFinite(tol) || tol<0) throw new Error("Tolerancia monetaria inválida: "+regla.id)
    if(regla.metodo_match==="importe_fecha"){
      const ventana=regla.ventana_dias ?? plantilla.config.ventana_dias_default
      if(!Number.isFinite(ventana)||ventana<0)throw new Error("Ventana de fechas inválida: "+regla.id)
    }
  }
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

    const candidatas: SugerenciaAgrupada[] = []
    const completaN = buscarAgrupados(pendCompania, pendContraparte, ventana, tolerancia, "compania", regla.id, candidatas)
    const completa1 = buscarAgrupados(pendContraparte, pendCompania, ventana, tolerancia, "contraparte", regla.id, candidatas)
    // An incomplete search cannot establish global uniqueness in this rule.
    if (completaN && completa1) sugerencias.push(...candidatas)
  }

  const resumen = construirResumen(resultados)
  return { movimientos: resultados, resumen, decisiones, sugerencias_agrupadas: quitarAgrupacionesAmbiguas(sugerencias) }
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
function registrarPar(cmp:MovimientoResultado,cont:MovimientoResultado,estado:EstadoConciliacion,nivel:number,criterio:string,score:number,decisiones:DecisionMotor[],evaluados:number,tolerancia:number,ventana:number|null=null,distancia:number|null=null,descartados?:DecisionMotor['candidatos_descartados']) {
  cmp.match_id=cont.id_unico;cont.match_id=cmp.id_unico
  cmp.estado=estado;cont.estado=estado
  cmp.diferencia_ars=cont.diferencia_ars=cmp.importe_ars-cont.importe_ars
  cmp.diferencia_usd=cont.diferencia_usd=cmp.importe_usd-cont.importe_usd
  decisiones.push({mov_compania_id_unico:cmp.id_unico,mov_contraparte_id_unico:cont.id_unico,nivel_match:nivel,criterio,score_confianza:score,clave_compania:cmp.clave_calculada??undefined,clave_contraparte:cont.clave_calculada??undefined,candidatos_evaluados:evaluados,candidatos_descartados:descartados,evidencia:{regla_id:cmp.regla_id,tolerancia_ars:tolerancia,tolerancia_usd:0.01,ventana_dias:ventana,distancia_dias:distancia,unicidad_reciproca:true}})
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
      registrarPar(a,b,estado,estado==="conciliado"?1:2,"clave",estado==="conciliado"?100:estado==="conciliado_dif_ars"?85:60,decisiones,possible.length,tolerancia,null,null,rs.filter(x=>x!==b).slice(0,10).map(x=>({id:x.id_unico,motivo:!compatibles(a,x)?"moneda_signo_o_importe_incompatible":"importe_fuera_de_tolerancia"})))
    }
  }
}
function matchPorImporteFecha(compania:MovimientoResultado[],contraparte:MovimientoResultado[],ventanaDias:number,tolerancia:number,decisiones:DecisionMotor[]) {
  if (!Number.isFinite(tolerancia)||tolerancia<0||!Number.isFinite(ventanaDias)||ventanaDias<0) return
  const distance=(a:MovimientoResultado,b:MovimientoResultado)=>a.fecha&&b.fecha?Math.abs(a.fecha.getTime()-b.fecha.getTime())/86400000:Infinity
  // Index both monetary dimensions. USD-only ledgers otherwise share ARS=0.
  type Dimension="importe_ars"|"importe_usd"
  const index=(rows:MovimientoResultado[])=>{
    const valid=rows.filter(r=>Number.isFinite(r.importe_ars)&&Number.isFinite(r.importe_usd))
    return {importe_ars:[...valid].sort((a,b)=>a.importe_ars-b.importe_ars),importe_usd:[...valid].sort((a,b)=>a.importe_usd-b.importe_usd)}
  }
  const left=index(compania),right=index(contraparte)
  const bound=(rows:MovimientoResultado[],key:Dimension,value:number,upper:boolean)=>{
    let lo=0,hi=rows.length
    while(lo<hi){const mid=lo+Math.floor((hi-lo)/2);if(rows[mid][key]<value||(upper&&rows[mid][key]===value))lo=mid+1;else hi=mid}
    return lo
  }
  const range=(a:MovimientoResultado,others:ReturnType<typeof index>,key:Dimension,tol:number)=>{
    const rows=others[key],value=a[key],margin=Number.EPSILON*Math.max(1,Math.abs(value),tol)*4
    return {rows,lo:bound(rows,key,value-tol-margin,false),hi:bound(rows,key,value+tol+margin,true)}
  }
  const nearest=(a:MovimientoResultado,others:ReturnType<typeof index>)=>{
    let one:MovimientoResultado|null=null,count=0,dist=Infinity,ties=0
    if(!Number.isFinite(a.importe_ars)||!Number.isFinite(a.importe_usd))return {one,count,dist}
    const ars=range(a,others,"importe_ars",tolerancia),usd=range(a,others,"importe_usd",0.01)
    const selected=ars.hi-ars.lo<=usd.hi-usd.lo?ars:usd
    for(let i=selected.lo;i<selected.hi;i++){
      const b=selected.rows[i],d=distance(a,b)
      if(!Number.isFinite(d)||d>ventanaDias||!importesExactos(a,b,tolerancia))continue
      count++
      if(d<dist){one=b;dist=d;ties=1}
      else if(d===dist){
        ties++
        // Zero is the minimum possible distance. A tie here can never
        // become unique; candidate count is only audited for accepted pairs.
        if(dist===0)return {one:null,count,dist}
      }
    }
    return {one:ties===1?one:null,count,dist}
  }
  const reverse=new Map<MovimientoResultado,ReturnType<typeof nearest>>()
  for(const a of compania){
    const {one:b,count,dist}=nearest(a,right)
    if(!b||a.match_id||b.match_id)continue
    let back=reverse.get(b)
    if(!back){back=nearest(b,left);reverse.set(b,back)}
    if(back.one!==a)continue
    registrarPar(a,b,"conciliado",3,"importe_fecha",Math.max(50,90-dist*5),decisiones,count,tolerancia,ventanaDias,dist)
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
// se aborta y se descartan las sugerencias de la regla completa.
const MAX_NODOS_COMBINACION = 20000

function buscarAgrupados(
  ladoN: MovimientoResultado[], ladoUno: MovimientoResultado[],
  ventanaDias: number, tolerancia: number, origenN: "compania" | "contraparte",
  reglaId: string, sugerencias: SugerenciaAgrupada[]
) {
  if (ladoN.length < 2 || ladoUno.length === 0) return true
  if (ladoN.length > 25) return false
  for (const uno of ladoUno) {
    if (!uno.fecha || !Number.isFinite(uno.fecha.getTime())) continue
    if (!Number.isFinite(uno.importe_ars) || !Number.isFinite(uno.importe_usd)) continue
    if (Math.abs(uno.importe_ars)+Math.abs(uno.importe_usd)<0.01) continue
    const candidatos=ladoN.filter(m=>compatibles(m,uno) && m.fecha &&
      Number.isFinite(m.fecha.getTime()) && Math.abs(m.fecha.getTime()-uno.fecha!.getTime())/86400000<=ventanaDias*3 &&
      Math.abs(m.importe_ars)+Math.abs(m.importe_usd)>=0.01 &&
      Math.abs(m.importe_ars)<=Math.abs(uno.importe_ars)+tolerancia &&
      Math.abs(m.importe_usd)<=Math.abs(uno.importe_usd)+0.01)
    const combos=buscarCombinaciones(candidatos,uno,tolerancia)
    // All feasible combinations are retained temporarily so global conflicts can
    // be removed symmetrically. An exhausted search is never treated as unique.
    if (combos===null) return false
    for(const combo of combos){
      const totalArs=combo.reduce((a,m)=>a+Math.abs(m.importe_ars),0)
      const totalUsd=combo.reduce((a,m)=>a+Math.abs(m.importe_usd),0)
      const importeUnoArs=Math.abs(uno.importe_ars),importeUnoUsd=Math.abs(uno.importe_usd)
      const ids=combo.map(m=>m.id_unico).sort()
      sugerencias.push({
        id_unico:"sugAgr_"+JSON.stringify([reglaId,origenN,uno.id_unico,ids]),
        tipo:origenN==="compania"?"N_a_1":"1_a_N",movs_lado_n:ids,mov_lado_1:uno.id_unico,
        origen_n:origenN,origen_1:origenN==="compania"?"contraparte":"compania",
        total_lado_n_ars:totalArs,total_lado_n_usd:totalUsd,
        importe_lado_1_ars:importeUnoArs,importe_lado_1_usd:importeUnoUsd,
        diferencia_ars:totalArs-importeUnoArs,diferencia_usd:totalUsd-importeUnoUsd,
        score_confianza:calcularScoreAgrupado(combo.length,totalArs,importeUnoArs,tolerancia),regla_id:reglaId
      })
    }
  }
  return true
}
function buscarCombinaciones(items:MovimientoResultado[],uno:MovimientoResultado,tol:number):MovimientoResultado[][]|null {
  const sorted=[...items].sort((a,b)=>a.id_unico.localeCompare(b.id_unico))
  const results:MovimientoResultado[][]=[]
  let nodes=0, exhausted=false
  const targetArs=uno.importe_ars,targetUsd=uno.importe_usd
  function search(start:number,ars:number,usd:number,chosen:MovimientoResultado[]){
    if(exhausted)return
    if(++nodes>MAX_NODOS_COMBINACION){exhausted=true;return}
    if(chosen.length>=2 && Math.abs(ars-targetArs)<=tol && Math.abs(usd-targetUsd)<=0.01)results.push([...chosen])
    if(chosen.length>=MAX_TAMANO_GRUPO)return
    // Sign compatibility makes the absolute sum monotonic per currency.
    if(Math.abs(ars)>Math.abs(targetArs)+tol || Math.abs(usd)>Math.abs(targetUsd)+0.01)return
    for(let i=start;i<sorted.length;i++){
      const m=sorted[i]
      chosen.push(m);search(i+1,ars+m.importe_ars,usd+m.importe_usd,chosen);chosen.pop()
      if(exhausted)return
    }
  }
  search(0,0,0,[])
  return exhausted?null:results
}
function quitarAgrupacionesAmbiguas(sugerencias:SugerenciaAgrupada[]):SugerenciaAgrupada[]{
  const counts=new Map<string,number>()
  for(const s of sugerencias)for(const id of [...s.movs_lado_n,s.mov_lado_1])counts.set(id,(counts.get(id)??0)+1)
  const perRule=new Map<string,number>()
  return sugerencias.filter(s=>[...s.movs_lado_n,s.mov_lado_1].every(id=>counts.get(id)===1))
    .sort((a,b)=>a.id_unico.localeCompare(b.id_unico))
    .filter(s=>{const key=s.regla_id??"";const n=perRule.get(key)??0;if(n>=MAX_GRUPOS_POR_REGLA)return false;perRule.set(key,n+1);return true})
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

export function construirResumen(movs: MovimientoResultado[], gruposAceptados: SugerenciaAgrupada[] = []): ResultadoConciliacion["resumen"] {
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

  const agrupados = new Set(gruposAceptados.flatMap(g=>[...g.movs_lado_n,g.mov_lado_1]))
  const individuales = movs.filter(m=>m.estado==="conciliado"&&!agrupados.has(m.id_unico)).length / 2
  return {
    coincidencias_individuales: individuales,
    grupos_conciliados: gruposAceptados.length,
    movimientos_conciliados: movs.filter(m=>m.estado==="conciliado"||m.estado==="conciliado_dif_ars"||m.estado==="conciliado_dif_real").length,
    total_compania: compania.length,
    total_contraparte: contraparte.length,
    conciliados: individuales + gruposAceptados.length,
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

/** Accept only a pending, unique, bilateral group. Original result remains immutable. */
export function aceptarAgrupacion(resultado: ResultadoConciliacionConLog, id: string, aceptadas: ReadonlySet<string>): ResultadoConciliacionConLog | null {
  const sug=resultado.sugerencias_agrupadas.find(s=>s.id_unico===id)
  if(!sug || aceptadas.has(id))return null
  const ids=[...sug.movs_lado_n,sug.mov_lado_1]
  if(sug.movs_lado_n.length<2||new Set(ids).size!==ids.length)return null
  const lookup=new Map(resultado.movimientos.map(m=>[m.id_unico,m]))
  if(ids.some(k=>lookup.get(k)?.estado!=="pendiente"))return null
  if(sug.movs_lado_n.some(k=>lookup.get(k)?.origen!==sug.origen_n)||lookup.get(sug.mov_lado_1)?.origen!==sug.origen_1||sug.origen_n===sug.origen_1)return null
  const selected=new Set(ids)
  const grupos=resultado.sugerencias_agrupadas.filter(s=>aceptadas.has(s.id_unico)||s.id_unico===id)
  const movimientos=resultado.movimientos.map(m=>selected.has(m.id_unico)?{
    ...m,estado:"conciliado" as const,match_id:m.id_unico===sug.mov_lado_1?sug.movs_lado_n[0]:sug.mov_lado_1
  }:m)
  return {...resultado,movimientos,resumen:construirResumen(movimientos,grupos)}
}
