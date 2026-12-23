import { NextRequest, NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"
import { causaCompatible, diagnosticarMemoria, leerPatron } from "@/lib/aprendizaje"
export const dynamic = "force-dynamic"
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const reply=(data:unknown,status=200)=>NextResponse.json(data,{status,headers:{"Cache-Control":"no-store"}})
export async function POST(req:NextRequest) {
 try {
  const token=req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1]
  if(!token) return reply({error:"Sesión requerida"},401)
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL,anon=process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,service=process.env.SUPABASE_SERVICE_ROLE_KEY
  if(!url||!anon||!service) return reply({error:"Configuración incompleta"},503)
  const options={auth:{persistSession:false,autoRefreshToken:false}}
  const {data:{user},error}=await createClient(url,anon,options).auth.getUser(token)
  if(error||!user) return reply({error:"Sesión inválida"},401)
  const b=await req.json()
  if(typeof b?.cuenta!=="string"||!uuid.test(b.cuenta)||typeof b.contraparte!=="string"||!uuid.test(b.contraparte)
    ||!Number.isInteger(b.anio)||b.anio<1900||b.anio>9999||!Number.isInteger(b.mes)||b.mes<1||b.mes>12) return reply({error:"Solicitud inválida"},400)
  const client=createClient(url,service,options)
  const scope={p_actor:user.id,p_cuenta:b.cuenta,p_contraparte:b.contraparte,p_anio:b.anio,p_mes:b.mes}
  if(b.feedback!==undefined){
   const f=b.feedback,patron=leerPatron(f?.patron)
   if(!patron||typeof f.evento!=="string"||!uuid.test(f.evento)||typeof f.ejecucion!=="string"||!uuid.test(f.ejecucion)||
      typeof f.movimiento!=="string"||!f.movimiento.trim()||f.movimiento.length>128||typeof f.causa!=="string"||!causaCompatible(patron.origen,f.causa)||
      (f.decision!=="aceptar"&&f.decision!=="rechazar"))return reply({error:"Feedback inválido"},400)
   const result=await client.rpc("d008_registrar_feedback",{...scope,p_evento:f.evento,p_ejecucion:f.ejecucion,p_movimiento:f.movimiento,p_patron:patron,p_causa:f.causa,p_decision:f.decision})
   if(result.error||result.data!==f.evento)return reply({error:"No se pudo verificar el registro de revisión"},result.error?.code==="42501"?403:result.error?.code==="22023"||result.error?.code==="23505"?409:503)
   return reply({evento:result.data})
  }
  const result=await client.rpc("d008_votos_clasificacion",scope)
  if(result.error||!Array.isArray(result.data)) return reply({error:"Memoria no disponible"},result.error?.code==="42501"?403:503)
  return reply({votos:result.data,diagnostico:diagnosticarMemoria(result.data)})
 }catch{return reply({error:"No se pudo consultar memoria"},400)}
}
