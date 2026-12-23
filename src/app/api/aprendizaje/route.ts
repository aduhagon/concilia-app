import { NextRequest, NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"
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
  const result=await createClient(url,service,options).rpc("d008_votos_clasificacion",{p_actor:user.id,p_cuenta:b.cuenta,p_contraparte:b.contraparte,p_anio:b.anio,p_mes:b.mes})
  if(result.error||!Array.isArray(result.data)) return reply({error:"Memoria no disponible"},result.error?.code==="42501"?403:503)
  return reply({votos:result.data})
 }catch{return reply({error:"No se pudo consultar memoria"},400)}
}
