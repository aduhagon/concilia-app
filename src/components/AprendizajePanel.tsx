"use client"
import {useEffect,useLayoutEffect,useRef,useState} from "react"
import {supabase} from "@/lib/supabase-client"
import {sugerirCausa,diagnosticarMemoria,type Voto,type Causa,type Patron} from "@/lib/aprendizaje"
import {STATUS_LABELS,type MovimientoResultado,type ClasificacionPendientes} from "@/types"

function patron(m:MovimientoResultado):Patron|null{
 if(!m.tipo_normalizado||!m.moneda) return null
 return {origen:m.origen,tipo_original:m.tipo_original,tipo_normalizado:m.tipo_normalizado,moneda:m.moneda,signo_ars:Math.sign(m.importe_ars),signo_usd:Math.sign(m.importe_usd)}
}
export default function AprendizajePanel({cuenta,contraparte,periodo,ejecucion,pendientes,clasificacion,rechazados,disabled,onAccept,onReject}:{
 cuenta:string;contraparte:string;periodo:string;ejecucion:string;pendientes:MovimientoResultado[];clasificacion:ClasificacionPendientes;rechazados:ReadonlySet<string>;disabled:boolean;onAccept:(id:string,causa:Causa)=>boolean;onReject:(id:string)=>boolean
}){
 const [votos,setVotos]=useState<Voto[]|null>(null)
 const [error,setError]=useState("")
 const [loading,setLoading]=useState(false)
 const [registrando,setRegistrando]=useState(false)
 const feedback=useRef<AbortController|null>(null)
 const intentos=useRef(new Map<string,string>())
 const latest=useRef({disabled,onAccept,onReject})
 useLayoutEffect(()=>{latest.current={disabled,onAccept,onReject}},[disabled,onAccept,onReject])
 const request=useRef<AbortController|null>(null)
 useEffect(()=>()=>{request.current?.abort();feedback.current?.abort()},[])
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
 async function revisar(m:MovimientoResultado,s:{causa:Causa},decision:"aceptar"|"rechazar"){
  if(feedback.current||latest.current.disabled)return
  const p=patron(m)
  if(!p)return
  const controller=new AbortController();feedback.current=controller
  setRegistrando(true);setError("")
  const key=JSON.stringify([m.id_unico,s.causa,decision])
  const evento=intentos.current.get(key)??crypto.randomUUID()
  intentos.current.set(key,evento)
  try{
   const meses=["enero","febrero","marzo","abril","mayo","junio","julio","agosto","septiembre","octubre","noviembre","diciembre"]
   const [mLabel,a]=periodo.trim().toLowerCase().split(/\s+/)
   const mes=meses.indexOf(mLabel)+1,anio=Number(a)
   const {data:{session}}=await supabase.auth.getSession()
   if(!session)throw Error("Sesión requerida.")
   const response=await fetch("/api/aprendizaje",{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${session.access_token}`},body:JSON.stringify({cuenta,contraparte,anio,mes,feedback:{evento,ejecucion,movimiento:m.id_unico,patron:p,causa:s.causa,decision}}),signal:controller.signal,cache:"no-store"})
   if(!response.ok|| (await response.json()).evento!==evento)throw Error("No se confirmó la auditoría. No se aplicó la sugerencia; podés reintentar o clasificar manualmente.")
   if(controller.signal.aborted)return
   if(latest.current.disabled){setError("Intención registrada; el borrador cambió y no se aplicó.");return}
   if(decision==="aceptar"){
    if(!latest.current.onAccept(m.id_unico,s.causa)){setError("Intención registrada; el borrador cambió y no se aplicó.");return}
   }else if(!latest.current.onReject(m.id_unico)){setError("Intención registrada; el borrador cambió y no se aplicó.");return}
   intentos.current.delete(key)
  }catch(e){if(!controller.signal.aborted)setError(e instanceof Error?e.message:"No se confirmó la auditoría")}
  finally{if(feedback.current===controller){feedback.current=null;if(!controller.signal.aborted)setRegistrando(false)}}
 }
 const diagnostico=votos===null?null:diagnosticarMemoria(votos)
 const sugerencias=votos===null?[]:pendientes.flatMap(m=>{
  if(m.estado!=="pendiente"||clasificacion[m.id_unico]||rechazados.has(m.id_unico))return []
  const p=patron(m);const s=p?sugerirCausa(p,votos):null
  return s?[{m,s}]:[]
 })
 return <section className="card space-y-3" aria-label="Sugerencias aprendidas">
  <h3 className="font-semibold">Sugerencias de clasificación</h3>
  <p className="text-xs">Solo períodos anteriores aprobados de esta cuenta. Las sugerencias no concilian movimientos ni sustituyen tu revisión.</p>
  <button type="button" className="btn btn-secondary" disabled={loading||registrando||disabled} onClick={cargar}>{loading?"Consultando…":"Consultar memoria aprobada"}</button>
  {error&&<p role="alert" className="text-sm text-error">{error}</p>}
  {diagnostico&&<p className="text-xs" aria-label="Madurez de memoria">{diagnostico.periodos} períodos con evidencia · {diagnostico.patrones} patrones · {diagnostico.maduros} aptos · {diagnostico.insuficientes} insuficientes · {diagnostico.conflictos} conflictivos. Se requieren 3 períodos concordantes por patrón.</p>}
  {votos!==null&&!sugerencias.length&&<p className="text-sm">No hay sugerencias con evidencia suficiente para estos pendientes.</p>}
  {sugerencias.slice(0,100).map(({m,s})=><div key={m.id_unico} className="border rounded p-3 space-y-2">
   <p className="text-sm break-words">{m.tipo_original} · {m.comprobante_raw} · {STATUS_LABELS[s.causa]}</p>
   <p className="text-xs">{s.explicacion}</p>
   <div className="flex flex-wrap gap-2">
    <button type="button" className="btn btn-secondary" disabled={disabled||registrando} onClick={()=>void revisar(m,s,"aceptar")}>Aceptar causa</button>
    <button type="button" className="btn btn-secondary" disabled={disabled||registrando} onClick={()=>void revisar(m,s,"rechazar")}>Rechazar</button>
   </div>
  </div>)}
  {registrando&&<p role="status" className="text-xs">Registrando intención de revisión…</p>}
  {sugerencias.length>100&&<p className="text-xs">Se muestran las primeras 100 sugerencias.</p>}
 </section>
}
