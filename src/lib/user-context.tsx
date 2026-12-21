"use client"

import { createContext, useContext, useEffect, useState } from "react"
import { supabase } from "@/lib/supabase-client"

type Usuario = {
  id: string
  nombre: string
  email: string
  rol: "admin" | "supervisor" | "operativo"
  grupo_id: string
  grupo_nombre: string
}

type UserContextValue = {
  usuario: Usuario | null
  cargando: boolean
}

const UserContext = createContext<UserContextValue>({ usuario: null, cargando: true })

export function UserProvider({ children }: { children: React.ReactNode }) {
  const [usuario, setUsuario] = useState<Usuario | null>(null)
  const [cargando, setCargando] = useState(true)

  useEffect(() => {
    let disposed = false
    let generation = 0
    let timer: ReturnType<typeof setTimeout> | undefined
    async function cargar() {
      const current = ++generation
      const isCurrent = () => !disposed && current === generation
      try {
        const { data: { user } } = await supabase.auth.getUser()
        if (!isCurrent()) return
        if (!user) { setUsuario(null); return }

        const { data, error } = await supabase
          .from("usuarios")
          .select("nombre, email, rol, grupo_id, grupos_trabajo(nombre)")
          .eq("id", user.id)
          .eq("activo", true)
          .maybeSingle()

        if (!isCurrent()) return

        if (error) {
          console.error("[user-context] error al leer usuario:", error)
          setUsuario(null)
          return
        }
        if (!data) {
          console.error("[user-context] no se encontró la fila del usuario", user.id)
          setUsuario(null)
          return
        }

        setUsuario({
          id: user.id,
          nombre: data.nombre,
          email: data.email,
          rol: data.rol as Usuario["rol"],
          grupo_id: data.grupo_id,
          grupo_nombre: (data.grupos_trabajo as any)?.nombre ?? "",
        })
      } catch (e) {
        if (!isCurrent()) return
        console.error("[user-context] error inesperado:", e)
        setUsuario(null)
      } finally {
        if (isCurrent()) setCargando(false)
      }
    }

    cargar()

    // Actualizar cuando cambia la sesión (login/logout)
    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, session) => {
      if (disposed) return
      generation++
      if (timer !== undefined) clearTimeout(timer)
      if (event === "SIGNED_OUT") {
        setUsuario(null)
        setCargando(false)
        return
      }
      // Never expose the previous identity while the new session resolves.
      setUsuario(previous => previous?.id === session?.user.id ? previous : null)
      // Defer Supabase calls until the auth callback has released its lock.
      timer = setTimeout(() => { void cargar() }, 0)
    })
    return () => {
      disposed = true
      generation++
      if (timer !== undefined) clearTimeout(timer)
      subscription.unsubscribe()
    }
  }, [])

  return (
    <UserContext.Provider value={{ usuario, cargando }}>
      {children}
    </UserContext.Provider>
  )
}

export function useUser() {
  return useContext(UserContext)
}
