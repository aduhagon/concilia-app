"use client"
import {useEffect,useRef,useState} from "react"
import {supabase} from "@/lib/supabase-client"
import {sugerirCausa,type Voto,type Causa,type Patron} from "@/lib/aprendizaje"
import {STATUS_LABELS,type MovimientoResultado,type ClasificacionPendientes} from "@/types"
import {registrar} from "@/lib/auditoria"

function patron(m:MovimientoResultado):Patron|null{
 if(!m.tipo_normalizado||!m.moneda) return null
 return {origen:m.origen,tipo_original:m.tipo_original,tipo_normalizado:m.tipo_normalizado,moneda:m.moneda,signo_ars:Math.sign(m.importe_ars),signo_usd:Math.sign(m.importe_usd)}
}
export default function AprendizajePanel({cuenta,contraparte,periodo,pendientes,clasificacion,disabled,onAccept}:{
 cuenta:string;contraparte:string;periodo:string;pendientes:MovimientoResultado[];clasificacion:ClasificacionPendientes;disabled:boolean;onAccept:(id:string,causa:Causa)=>boolean
}){
 const [votos,setVotos]=useState<Voto[]|null>(null)
 const [error,setError]=useState("")
 const [loading,setLoading]=useState(false)
 const [rechazados,setRechazados]=useState<Set<string>>(new Set())
 const request=useRef<AbortController|null>(null)
 useEffect(()=>()=>request.current?.abort(),[])
 async function cargar(){
  request.current?.abort()
  const controller=new AbortController();request.current=controller
  setLoading(true);setError("");setVotos(null)
  try{
   const meses=["enero","febrero","marzo","abril","mayo","junio","julio","agosto","septiembre","octubre","noviembre","diciembre"]
   const [m,a]=periodo.trim().toLowerCase().split(/\s+/)
   const mes=meses.indexOf(m)+1,anio=Number(a)
   if(!mes||!Number.isInteger(anio))throw Error("Seleccioná un período válido.")
   const {data:{session}}=await supabase.auth.getSession()
   if(!session)throw Error("Sesión requerida.")
   const response=await fetch("/api/aprendizaje",{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${session.access_token}`},body:JSON.stringify({cuenta,contraparte,anio,mes}),signal:controller.signal,cache:"no-store"})
   if(!response.ok)throw Error("Memoria no disponible. La clasificación manual sigue habilitada.")
   const data=await response.json()
   if(!Array.isArray(data.votos))throw Error("Respuesta de memoria no verificable.")
   if(!controller.signal.aborted)setVotos(data.votos)
  }catch(e){if(!controller.signal.aborted)setError(e instanceof Error?e.message:"Error de memoria")}
  finally{if(!controller.signal.aborted)setLoading(false)}
 }
 const sugerencias=votos===null?[]:pendientes.flatMap(m=>{
  if(m.estado!=="pendiente"||clasificacion[m.id_unico]||rechazados.has(m.id_unico))return []
  const p=patron(m);const s=p?sugerirCausa(p,votos):null
  return s?[{m,s}]:[]
 })
 return <section className="card space-y-3" aria-label="Sugerencias aprendidas">
  <h3 className="font-semibold">Sugerencias de clasificación</h3>
  <p className="text-xs">Solo períodos anteriores aprobados de esta cuenta. Las sugerencias no concilian movimientos ni sustituyen tu revisión.</p>
  <button type="button" className="btn btn-secondary" disabled={loading||disabled} onClick={cargar}>{loading?"Consultando…":"Consultar memoria aprobada"}</button>
  {error&&<p role="alert" className="text-sm text-error">{error}</p>}
  {votos!==null&&!sugerencias.length&&<p className="text-sm">No hay sugerencias con evidencia suficiente para estos pendientes.</p>}
  {sugerencias.slice(0,100).map(({m,s})=><div key={m.id_unico} className="border rounded p-3 space-y-2">
   <p className="text-sm break-words">{m.tipo_original} · {m.comprobante_raw} · {STATUS_LABELS[s.causa]}</p>
   <p className="text-xs">{s.explicacion}</p>
   <div className="flex flex-wrap gap-2">
    <button type="button" className="btn btn-secondary" disabled={disabled} onClick={()=>{
     if(!onAccept(m.id_unico,s.causa))return
     void registrar(supabase,{accion:"aprendizaje_aceptado",tabla_afectada:"movimientos",valor_nuevo:{cuenta,causa:s.causa,periodos:s.periodos,confianza:s.confianza},observacion:"Sugerencia aplicada a borrador; no constituye aprobación"})
    }}>Aceptar causa</button>
    <button type="button" className="btn btn-secondary" disabled={disabled} onClick={()=>{
     setRechazados(prev=>new Set([...prev,m.id_unico]))
     void registrar(supabase,{accion:"aprendizaje_rechazado",tabla_afectada:"movimientos",valor_nuevo:{cuenta,causa:s.causa,periodos:s.periodos},observacion:"Rechazo local; no entrena el modelo"})
    }}>Rechazar</button>
   </div>
  </div>)}
  {sugerencias.length>100&&<p className="text-xs">Se muestran las primeras 100 sugerencias.</p>}
 </section>
}
