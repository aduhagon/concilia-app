// src/app/api/activar/route.ts
//
// Activación de cuenta server-side.
//
// Por qué existe: la tabla `invitaciones` tiene RLS que solo permite SELECT a
// usuarios YA autenticados (admin/supervisor del mismo grupo). Un invitado nuevo
// es rol `anon` y no puede leer su propia invitación desde el cliente. Por eso
// toda la lógica vive acá, usando el SERVICE ROLE KEY que bypassa RLS.
//
// GET  ?token=...  -> valida el token y devuelve { email, nombre, grupo_nombre }
//                     para pintar el saludo, sin necesidad de sesión.
// POST { token, password } -> crea el usuario en Auth (ya confirmado),
//                     reserva la invitación una sola vez y crea un perfil nuevo.

import { NextRequest, NextResponse } from "next/server"
import { createClient } from "@supabase/supabase-js"

export const dynamic = "force-dynamic"

// Cliente admin: service role, sin persistencia de sesión. Nunca se expone al browser.
function admin() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY
  if (!url || !key) {
    throw new Error("Faltan variables de entorno de Supabase (URL o SERVICE_ROLE_KEY).")
  }
  return createClient(url, key, {
    auth: { autoRefreshToken: false, persistSession: false },
  })
}

// ---- Validación del token (para el saludo) ----
export async function GET(req: NextRequest) {
  try {
    const token = req.nextUrl.searchParams.get("token")
    if (typeof token !== "string" || !token || token.length > 512) {
      return NextResponse.json({ error: "Falta el token." }, { status: 400 })
    }

    const db = admin()
    const { data: inv, error } = await db
      .from("invitaciones")
      .select("email, nombre, usado, expira_at, grupos_trabajo(nombre)")
      .eq("token", token)
      .maybeSingle()

    if (error) {
      console.error("[activar][GET]", error.message)
      return NextResponse.json({ error: "Error al validar el link." }, { status: 500 })
    }
    if (!inv) {
      return NextResponse.json({ error: "invalido" }, { status: 404 })
    }
    if (inv.usado) {
      return NextResponse.json({ error: "usado" }, { status: 410 })
    }
    if (new Date(inv.expira_at) < new Date()) {
      return NextResponse.json({ error: "expirado" }, { status: 410 })
    }

    return NextResponse.json({
      email: inv.email,
      nombre: inv.nombre,
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      grupo_nombre: (inv.grupos_trabajo as any)?.nombre ?? "",
    })
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Error desconocido"
    console.error("[activar][GET]", msg)
    return NextResponse.json({ error: "Error interno de activación." }, { status: 500 })
  }
}

// ---- Activación efectiva ----
export async function POST(req: NextRequest) {
  try {
    const { token, password } = (await req.json()) as {
      token?: string
      password?: string
    }

    if (typeof token !== "string" || !token || token.length > 512) {
      return NextResponse.json({ error: "Falta el token." }, { status: 400 })
    }
    if (typeof password !== "string" || password.length < 8 || new TextEncoder().encode(password).length > 72) {
      return NextResponse.json(
        { error: "La contraseña debe tener al menos 8 caracteres y no superar 72 bytes." },
        { status: 400 }
      )
    }

    const db = admin()

    // 1. Traer la invitación completa (bypassa RLS por service role).
    const { data: inv, error: invErr } = await db
      .from("invitaciones")
      .select("id, email, nombre, rol, grupo_id, usado, expira_at")
      .eq("token", token)
      .maybeSingle()

    if (invErr) {
      console.error("[activar][POST] lookup", invErr.message)
      return NextResponse.json({ error: "Error al validar el link." }, { status: 500 })
    }
    if (!inv) {
      return NextResponse.json({ error: "El link de activación no es válido." }, { status: 404 })
    }
    if (inv.usado) {
      return NextResponse.json({ error: "Este link ya fue usado." }, { status: 410 })
    }
    if (new Date(inv.expira_at) < new Date()) {
      return NextResponse.json({ error: "El link expiró. Pedí uno nuevo." }, { status: 410 })
    }

    // Claim the invitation exactly once before making any external Auth changes.
    // Fail closed: a failed activation needs an administrator-reviewed new invitation.
    const { data: claimed, error: claimErr } = await db.from("invitaciones")
      .update({ usado: true })
      .eq("id", inv.id)
      .eq("token", token)
      .eq("usado", false)
      .gt("expira_at", new Date().toISOString())
      .select("id, email, nombre, rol, grupo_id")
      .maybeSingle()
    if (claimErr) return NextResponse.json({ error: "No se pudo reservar la invitación." }, { status: 500 })
    if (!claimed) return NextResponse.json({ error: "Invitación usada o expirada." }, { status: 410 })

    // Never reset an existing account or change its group/role using an invitation.
    const { data: created, error: createErr } = await db.auth.admin.createUser({
      email: claimed.email,
      password,
      email_confirm: true,
      user_metadata: { nombre: claimed.nombre },
    })
    if (createErr || !created.user?.id) {
      console.error("[activar][POST] createUser failed after claim", claimed.id)
      return NextResponse.json({ error: "No se pudo activar la cuenta. Contactá a tu supervisor para revisar la invitación." }, { status: 409 })
    }

    const { error: profileErr } = await db.from("usuarios").insert({
      id: created.user.id,
      nombre: claimed.nombre,
      email: claimed.email,
      rol: claimed.rol,
      grupo_id: claimed.grupo_id,
      activo: true,
      primer_login: false,
      updated_at: new Date().toISOString(),
    })
    if (profileErr) {
      console.error("[activar][POST] profile failed after claim", claimed.id)
      return NextResponse.json({ error: "Activación incompleta. Contactá a tu supervisor para revisión." }, { status: 500 })
    }

    return NextResponse.json({ ok: true, email: claimed.email })
  } catch (e) {
    const msg = e instanceof Error ? e.message : "Error desconocido"
    console.error("[activar][POST]", msg)
    return NextResponse.json({ error: "Error interno de activación." }, { status: 500 })
  }
}
