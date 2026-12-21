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
    const { password } = await req.json()
    if (typeof password !== "string" || password.length < 8 || password.length > 1024)
      return NextResponse.json({error:"Contraseña inválida"},{status:400})
    const options = {auth:{persistSession:false,autoRefreshToken:false}}
    const auth = createClient(url,anon,{...options,global:{headers:{Authorization:"Bearer "+token}}})
    const {data:{user},error} = await auth.auth.getUser(token)
    if (error || !user) return NextResponse.json({error:"Sesión inválida"},{status:401})
    const db = createClient(url,service,options)
    const profile = await db.from("usuarios").select("id,activo").eq("id",user.id).single()
    if (profile.error || !profile.data?.activo) return NextResponse.json({error:"Usuario no habilitado"},{status:403})
    // GoTrue validates the caller session and changes only their own password.
    const changed = await fetch(url.replace(/\/$/, "") + "/auth/v1/user", {
      method: "PUT",
      headers: { apikey: anon, Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: JSON.stringify({ password }),
      cache: "no-store",
    })
    const changedUser = changed.ok ? await changed.json() : null
    if (!changed.ok || changedUser?.id !== user.id)
      return NextResponse.json({error:"No se pudo actualizar la contraseña"},{status:400})
    const result = await db.rpc("d002_completar_primer_login",{p_actor:user.id})
    if (result.error) return NextResponse.json({error:"Contraseña actualizada, pero falta completar el perfil. Reintentá o contactá al administrador."},{status:409})
    return NextResponse.json({ok:true})
  } catch { return NextResponse.json({error:"No se pudo procesar la solicitud"},{status:400}) }
}
