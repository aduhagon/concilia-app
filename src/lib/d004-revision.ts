import {transitionPermissions,type TransitionActor,type TransitionRecord} from "./d002-transition-ui"
import type {AjusteManual} from "@/types"
import {clasificacionGuardadaValida,posterioridadLegada} from "./clasificacion-pendientes"
type Header={saldo_final_compania_ars:number|null;saldo_final_compania_usd:number|null;saldo_final_contraparte_ars:number|null;saldo_final_contraparte_usd:number|null;diferencia_final_ars:number|null;ajustes_manuales:AjusteManual[]}
type Mov={origen:"compania"|"contraparte";estado_conciliacion:string;importe_ars:number;importe_usd:number}
const numero=(v:unknown):number|null=>v===null||v===undefined||v===""||!Number.isFinite(Number(v))?null:Number(v)
export function importeInformado(v:number|null){const n=numero(v);return n===null?"No informado":n.toLocaleString("es-AR",{minimumFractionDigits:2,maximumFractionDigits:2})}
export function esExcepcion(m:Mov){return m.estado_conciliacion!=="conciliado"}
export function controlGuardado(c:Header,movs:Mov[],lecturaCompleta:boolean){
 const difference=(a:unknown,b:unknown)=>{const x=numero(a),y=numero(b);return x===null||y===null?null:x-y}
 const totalArs=difference(c.saldo_final_compania_ars,c.saldo_final_contraparte_ars),totalUsd=difference(c.saldo_final_compania_usd,c.saldo_final_contraparte_usd)
 // Saved evidence keeps its original amounts and classification, including legacy rows.
 const clasificados=movs.filter(m=>clasificacionGuardadaValida(m.origen,m.estado_conciliacion))
 const legados=movs.filter(m=>posterioridadLegada(m.origen,m.estado_conciliacion)).length
 const ajustes=c.ajustes_manuales??[]
 const validos=ajustes.filter(a=>a.id&&ajustes.filter(b=>b.id===a.id).length===1&&a.concepto?.trim()&&a.fecha&&numero(a.importe_ars)!==null&&numero(a.importe_usd)!==null)
 const completo=lecturaCompleta&&movs.length>0&&totalArs!==null&&totalUsd!==null&&movs.every(m=>numero(m.importe_ars)!==null&&numero(m.importe_usd)!==null)&&ajustes.length===validos.length
 const sum=(key:"importe_ars"|"importe_usd")=>clasificados.reduce((s,m)=>s+(m.origen==="compania"?1:-1)*Number(m[key]),0)+validos.reduce((s,a)=>s+Number(a[key]),0)
 const ars=completo&&totalArs!==null?totalArs-sum("importe_ars"):null,usd=completo&&totalUsd!==null?totalUsd-sum("importe_usd"):null
 const sinResolver=movs.some(m=>m.estado_conciliacion!=="conciliado"&&!clasificados.includes(m))
 const registrado=numero(c.diferencia_final_ars)
 const ok=ars!==null&&usd!==null&&registrado!==null&&Math.abs(ars-registrado)<0.01&&Math.abs(ars)<0.01&&Math.abs(usd)<0.01&&!sinResolver
 return {totalArs,totalUsd,ars,usd,completo,ok,legados}
}
export function siguienteAccion(a:TransitionActor|null,r:TransitionRecord){
 const p=transitionPermissions(a,r)
 if(r.estado==="aprobado")return "Aprobada · consultar evidencia vigente"
 if(r.estado==="reabierto")return "Reabierta · edición aún no habilitada"
 if(p.approve)return "Supervisor: revisar evidencia y aprobar"
 if(r.estado==="cerrado_operativo")return "Pendiente de aprobación por un supervisor independiente"
 if(p.close)return "Revisar excepciones y realizar cierre operativo"
 return "Consultar estado · sin acción autorizada para este usuario"
}
