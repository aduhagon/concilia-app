import { NextRequest, NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"
import { movimientoGuardable } from "@/lib/clasificacion-pendientes"

export const dynamic = "force-dynamic"
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

export async function POST(req: NextRequest) {
  try {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL
    const anon = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
    const service = process.env.SUPABASE_SERVICE_ROLE_KEY
    if (!url || !anon || !service) return NextResponse.json({error:"Configuración incompleta"},{status:503})
    const token = req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1]
    if (!token) return NextResponse.json({error:"Sesión requerida"},{status:401})
    const options = {auth:{persistSession:false,autoRefreshToken:false}}
    const auth = createClient(url,anon,options)
    const {data:{user},error} = await auth.auth.getUser(token)
    if (error || !user) return NextResponse.json({error:"Sesión inválida"},{status:401})
    const body = await req.json()
    if (!body || typeof body.id !== "string" || !uuid.test(body.id) ||
        !body.header || typeof body.header !== "object" || Array.isArray(body.header) ||
        ![body.archivos,body.movimientos,body.agrupaciones,body.decisiones].every(Array.isArray))
      return NextResponse.json({error:"Solicitud inválida"},{status:400})
    if (!body.movimientos.every(movimientoGuardable))
      return NextResponse.json({error:"Clasificación u origen de movimiento incompatible"},{status:422})
    // Actor comes from verified session, never from browser payload.
    const db = createClient(url,service,options)
    const result = await db.rpc("d002_guardar_conciliacion",{
      p_id:body.id,p_actor:user.id,p_header:body.header,p_archivos:body.archivos,
      p_movimientos:body.movimientos,p_agrupaciones:body.agrupaciones,p_decisiones:body.decisiones
    })
    if (result.error) return NextResponse.json({error:"No se pudo guardar la conciliación",code:result.error.code},
      {status:result.error.code==="42501"?403:result.error.code==="23505"?409:422})
    if (result.data !== body.id) return NextResponse.json({error:"Respuesta de guardado no verificable"},{status:502})
    return NextResponse.json({ok:true,id:result.data},{status:201})
  } catch {
    return NextResponse.json({error:"No se pudo procesar la solicitud"},{status:400})
  }
}
