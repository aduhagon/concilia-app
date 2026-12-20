"use client"
import {useMemo,useState} from "react"
import type {ResultadoConciliacionConLog} from "@/lib/motor-conciliacion"
const fmt=(n:number)=>n.toLocaleString("es-AR",{minimumFractionDigits:2,maximumFractionDigits:2})
export default function DecisionesMotorView({resultado}:{resultado:ResultadoConciliacionConLog}){
 const [q,setQ]=useState(""),[pagina,setPagina]=useState(0)
 const index=useMemo(()=>new Map(resultado.movimientos.map(m=>[m.id_unico,m])),[resultado.movimientos])
 const filtradas=useMemo(()=>resultado.decisiones.filter(d=>[d.criterio,d.clave_compania,d.clave_contraparte,index.get(d.mov_compania_id_unico)?.comprobante_raw,index.get(d.mov_contraparte_id_unico)?.comprobante_raw].some(v=>v?.toLowerCase().includes(q.toLowerCase().trim()))||!q.trim()),[resultado.decisiones,index,q])
 const max=Math.max(0,Math.ceil(filtradas.length/25)-1),actual=Math.min(pagina,max)
 return <section className="card space-y-3">
  <h3 className="font-semibold">Decisiones individuales del motor</h3>
  <p className="text-xs text-ink-500">Evidencia de esta ejecución. El puntaje es heurístico, no una probabilidad estadística ni una aprobación.</p>
  <input aria-label="Buscar decisiones" className="input w-full" placeholder="Buscar comprobante, clave o criterio" value={q} onChange={e=>{setQ(e.target.value);setPagina(0)}}/>
  <p className="text-xs">{filtradas.length} decisiones encontradas</p>
  {filtradas.slice(actual*25,actual*25+25).map(d=>{
   const a=index.get(d.mov_compania_id_unico),b=index.get(d.mov_contraparte_id_unico),e=d.evidencia
   if(!a||!b)return <p key={d.mov_compania_id_unico} className="text-error">Decisión sin movimiento relacionado</p>
   return <details key={d.mov_compania_id_unico} className="border border-ink-200 rounded-md p-3">
    <summary className="cursor-pointer text-sm font-medium break-words">{a.comprobante_raw||a.id_unico} ↔ {b.comprobante_raw||b.id_unico} · {d.criterio==="clave"?"Clave":"Importe y fecha"} · {a.estado}</summary>
    <div className="grid grid-cols-1 md:grid-cols-2 gap-2 mt-3 text-xs">
     <div>Compañía: ARS {fmt(a.importe_ars)} / USD {fmt(a.importe_usd)}</div>
     <div>Contraparte: ARS {fmt(b.importe_ars)} / USD {fmt(b.importe_usd)}</div>
     <div>Diferencia ARS: {fmt(a.importe_ars-b.importe_ars)}</div><div>Diferencia USD: {fmt(a.importe_usd-b.importe_usd)}</div>
     <div>Candidatos compatibles o elegibles: {d.candidatos_evaluados}</div><div>Puntaje heurístico: {d.score_confianza}</div>
     {e&&<><div>Regla: {e.regla_id??"Sin ID"}</div><div>Tolerancia ARS {fmt(e.tolerancia_ars)} / USD {fmt(e.tolerancia_usd)}</div><div>Unicidad recíproca: {e.unicidad_reciproca?"Sí":"No"}</div>{e.ventana_dias!==null&&<div>Distancia: {e.distancia_dias?.toFixed(2)} días / ventana: {e.ventana_dias}</div>}</>}
    </div>
    {d.candidatos_descartados?.length?<div className="mt-2 text-xs"><strong>Descartes registrados (máximo 10)</strong>{d.candidatos_descartados.map(x=><div key={x.id}>{index.get(x.id)?.comprobante_raw||x.id}: {x.motivo.replaceAll("_"," ")}</div>)}</div>:<p className="text-xs mt-2 text-ink-500">Sin detalle individual de descartes registrado.</p>}
   </details>
  })}
  <div className="flex items-center justify-between gap-2"><button type="button" className="btn btn-secondary" disabled={actual===0} onClick={()=>setPagina(actual-1)}>Anterior</button><span className="text-xs">{actual+1} / {max+1}</span><button type="button" className="btn btn-secondary" disabled={actual===max} onClick={()=>setPagina(actual+1)}>Siguiente</button></div>
 </section>
}
