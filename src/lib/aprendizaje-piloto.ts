import {causaCompatible,clavePatron,sugerirCausa,type Patron,type Voto} from "./aprendizaje.ts"
import {posterioridadLegada} from "./clasificacion-pendientes.ts"

const CAUSAS=["posterior_msu","no_contraparte","posterior_contraparte","pendiente_msu","arrastre","sin_clasificar"]
export type CasoPiloto=Patron & {
 organizacion:string;cuenta:string;contraparte:string;caso:string;periodo:number;causa:string
 aprobadoEn:string;corteDecision:string;firmaVigente:boolean;aprobacionIndependiente:boolean;verdadIndependiente:boolean
}
const CAMPOS=new Set(["organizacion","cuenta","contraparte","caso","periodo","causa","aprobadoEn","corteDecision","firmaVigente","aprobacionIndependiente","verdadIndependiente","origen","tipo_original","tipo_normalizado","moneda","signo_ars","signo_usd"])
const fecha=(x:unknown):number=>{
 if(typeof x!=="string"||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(x))return NaN
 const n=Date.parse(x)
 return Number.isFinite(n)&&new Date(n).toISOString()===x.replace(/Z$/,x.includes(".")?"Z":".000Z")?n:NaN
}
const token=(v:unknown):v is string=>typeof v==="string"&&/^[A-Za-z0-9_-]{1,128}$/.test(v)
const scope=(r:CasoPiloto)=>JSON.stringify([r.organizacion,r.cuenta,r.contraparte])
function parse(value:unknown):CasoPiloto{
 if(!value||typeof value!=="object"||Array.isArray(value))throw Error("Caso inválido")
 const r=value as Record<string,unknown>
 if(Object.keys(r).some(k=>!CAMPOS.has(k))||
    (r.origen!=="compania"&&r.origen!=="contraparte")||(r.moneda!=="ARS"&&r.moneda!=="USD")||
    typeof r.tipo_original!=="string"||typeof r.tipo_normalizado!=="string"||r.tipo_original.length>256||r.tipo_normalizado.length>256||
    typeof r.signo_ars!=="number"||typeof r.signo_usd!=="number"||![-1,0,1].includes(r.signo_ars)||![-1,0,1].includes(r.signo_usd)||!token(r.organizacion)||!token(r.cuenta)||!token(r.contraparte)||!token(r.caso)||
    typeof r.periodo!=="number"||!Number.isInteger(r.periodo)||r.periodo<1900*12+1||r.periodo>9999*12+12||
    typeof r.causa!=="string"||!CAUSAS.includes(r.causa)||typeof r.aprobadoEn!=="string"||typeof r.corteDecision!=="string"||
    !Number.isFinite(fecha(r.aprobadoEn))||!Number.isFinite(fecha(r.corteDecision))||fecha(r.corteDecision)>=fecha(r.aprobadoEn)||
    typeof r.firmaVigente!=="boolean"||typeof r.aprobacionIndependiente!=="boolean"||typeof r.verdadIndependiente!=="boolean")throw Error("Proyección histórica inválida o no minimizada")
 return {origen:r.origen,tipo_original:r.tipo_original,tipo_normalizado:r.tipo_normalizado,moneda:r.moneda,signo_ars:r.signo_ars,signo_usd:r.signo_usd,organizacion:r.organizacion,cuenta:r.cuenta,contraparte:r.contraparte,caso:r.caso,periodo:r.periodo,causa:r.causa,
  aprobadoEn:r.aprobadoEn,corteDecision:r.corteDecision,firmaVigente:r.firmaVigente,aprobacionIndependiente:r.aprobacionIndependiente,verdadIndependiente:r.verdadIndependiente}
}
/** Walk-forward evaluation. Input flags attest the exporter's verification, not cryptographic verification by this local process. */
export function evaluarHistorico(input:unknown){
 if(!Array.isArray(input)||input.length>20000)throw Error("Se requiere arreglo de hasta 20000 casos")
 const unicos=new Map<string,CasoPiloto>()
 for(const raw of input){
  const r=parse(raw),k=JSON.stringify([scope(r),r.periodo,r.caso])
  const previo=unicos.get(k)
  if(previo&&JSON.stringify(previo)!==JSON.stringify(r))throw Error("Caso duplicado con evidencia contradictoria")
  unicos.set(k,r)
 }
 const fuentes=[...unicos.values()].filter(r=>r.firmaVigente&&r.aprobacionIndependiente)
 const excluidosLegados=fuentes.filter(r=>posterioridadLegada(r.origen,r.causa)).length
 const porAmbito=new Map<string,CasoPiloto[]>()
 for(const r of fuentes){const k=scope(r),xs=porAmbito.get(k)??[];xs.push(r);porAmbito.set(k,xs)}
 let objetivos=0,sugerencias=0,aciertos=0,abstenciones=0,excesoLimite=0
 const gruposPrediccion=new Set<string>()
 for(const t of fuentes){
  if(!t.verdadIndependiente||!clavePatron(t)||!causaCompatible(t.origen,t.causa))continue
  objetivos++
  const votos=new Map<string,Voto>()
  for(const r of porAmbito.get(scope(t))??[]){
   if(r.periodo<t.periodo-12||r.periodo>=t.periodo||fecha(r.aprobadoEn)>=fecha(t.corteDecision))continue
   const v:Voto={origen:r.origen,tipo_original:r.tipo_original,tipo_normalizado:r.tipo_normalizado,moneda:r.moneda,signo_ars:r.signo_ars,signo_usd:r.signo_usd,periodo:r.periodo,causa:r.causa}
   votos.set(JSON.stringify([v.origen,v.tipo_original,v.tipo_normalizado,v.moneda,v.signo_ars,v.signo_usd,v.periodo,v.causa]),v)
   if(votos.size>5000)break
  }
  if(votos.size>5000){excesoLimite++;abstenciones++;continue}
  const s=sugerirCausa(t,[...votos.values()])
  if(!s){abstenciones++;continue}
  sugerencias++;gruposPrediccion.add(JSON.stringify([scope(t),t.periodo,clavePatron(t)]))
  if(s.causa===t.causa)aciertos++
 }
 const precision=sugerencias?aciertos/sugerencias:null
 return {entrada:input.length,casosUnicos:unicos.size,fuentesElegibles:fuentes.length-excluidosLegados,excluidosLegados,objetivos,sugerencias,aciertos,
  falsosPositivos:sugerencias-aciertos,abstenciones,excesoLimite,gruposPrediccion:gruposPrediccion.size,
  precision,cobertura:objetivos?sugerencias/objetivos:null,tasaErrorSugerencias:sugerencias?(sugerencias-aciertos)/sugerencias:null,
  muestraSuficiente:sugerencias>=30,puertaPrecision:sugerencias>=30&&precision!==null&&precision>=0.95}
}
