import { NextRequest, NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"

export const dynamic = "force-dynamic"

export async function POST(req: NextRequest) {
  try {
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL
    const anon = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY
    const service = process.env.SUPABASE_SERVICE_ROLE_KEY
    if (!url || !anon || !service) return NextResponse.json({error:"Configuración incompleta"},{status:503})
    const token = req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1]
    if (!token) return NextResponse.json({error:"Sesión requerida"},{status:401})
    const { id, accion, password, observacion } = await req.json()
    if (typeof id !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id) ||
        !["cerrado_operativo","aprobado","reabierto"].includes(accion) ||
        typeof observacion !== "string" || observacion.length > 2000 ||
        typeof password !== "string" || !password || password.length > 1024)
      return NextResponse.json({error:"Solicitud inválida"},{status:400})
    const options = {auth:{persistSession:false,autoRefreshToken:false}}
    const auth = createClient(url,anon,options)
    const {data:{user},error} = await auth.auth.getUser(token)
    if (error || !user?.email) return NextResponse.json({error:"Sesión inválida"},{status:401})
    const verified = await auth.auth.signInWithPassword({email:user.email,password})
    if (verified.error || verified.data.user?.id !== user.id)
      return NextResponse.json({error:"Credenciales inválidas",code:"CREDENTIALS"},{status:403})
    // Service-only RPC must independently validate actor, group, state and segregation.
    const db = createClient(url,service,options)
    const result = await db.rpc("d002_transicion_conciliacion",{
      p_id:id,p_actor:user.id,p_accion:accion,p_observacion:observacion
    })
    if (result.error) return NextResponse.json({error:"No se pudo completar la transición"},
      {status:result.error.code==="42501"?403:409})
    return NextResponse.json({ok:true})
  } catch {
    return NextResponse.json({error:"No se pudo procesar la solicitud"},{status:400})
  }
}
