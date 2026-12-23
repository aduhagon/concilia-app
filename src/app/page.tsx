"use client"

export const dynamic = "force-dynamic"

import { useEffect, useState } from "react"
import Link from "next/link"
import { supabase } from "@/lib/supabase-client"
import {
  CheckCircle2, AlertCircle, ArrowRight, Building2,
  Plus, Clock, Bell, TrendingUp, Users, Calendar, Timer
} from "lucide-react"
import { presentarDiferencia } from "@/lib/diferencia-dashboard"
import CategoriaBadge from "@/components/CategoriaBadge"
import { calcularEstado, tieneAlertaSemanal, compararUrgencia } from "@/lib/estado-cuenta"

type Rol = "admin" | "supervisor" | "operativo" | null

type CuentaOperativo = {
  id: string
  nombre: string
  cuit: string | null
  categoria: string | null
  sociedad: string | null
  prox_conciliacion: string | null
  prox_alerta: string | null
  ultima_conc: {
    id: string
    periodo_label: string | null
    diferencia_final_ars: number | null
    created_at: string
    saldo_final_compania_ars: number | null
    estado: string | null
  } | null
  total_conciliaciones: number
  estado: "conciliada" | "pendiente" | "vencida" | "sin_iniciar"
  alerta_semanal: boolean
}

// Para el panel de aprobaciones pendientes del supervisor
type ConcPendienteAprobacion = {
  id: string
  contraparte_nombre: string
  periodo_label: string | null
  cerrado_fecha: string | null
  diferencia_final_ars: number | null
}

export default function HomePage() {
  const [rol, setRol] = useState<Rol>(null)
  const [nombre, setNombre] = useState("")
  const [usuarioId, setUsuarioId] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState(false)

  const [cuentas, setCuentas] = useState<CuentaOperativo[]>([])

  const [statsSuper, setStatsSuper] = useState({
    total: 0, conciliadas: 0, vencidas: 0, pendientes: 0, alertas: 0
  })

  // B: conciliaciones esperando aprobación del supervisor
  const [pendientesAprobacion, setPendientesAprobacion] = useState<ConcPendienteAprobacion[]>([])

  useEffect(() => {
    let vigente = true
    async function cargarCuentasOperativo(uid: string) {
      const { data, error } = await supabase
        .rpc("get_cuentas_operativo", { p_usuario_id: uid })

      if (error) { console.error("get_cuentas_operativo:", error); throw new Error("No se pudo cargar el tablero") }

      const items: CuentaOperativo[] = (data ?? []).map((c: any) => ({
        id: c.id,
        nombre: c.nombre,
        cuit: c.cuit,
        categoria: c.categoria,
        sociedad: c.sociedad,
        prox_conciliacion: c.prox_conciliacion,
        prox_alerta: c.prox_alerta,
        ultima_conc: c.ultima_id ? {
          id: c.ultima_id,
          periodo_label: c.ultima_periodo_label,
          diferencia_final_ars: c.ultima_diferencia_ars,
          created_at: c.ultima_created_at,
          saldo_final_compania_ars: c.ultima_saldo_compania,
          estado: c.ultima_estado,
        } : null,
        total_conciliaciones: Number(c.total_conciliaciones),
        estado: calcularEstado({
          ultima_conciliacion: c.ultima_created_at ?? null,
          prox_conciliacion: c.prox_conciliacion,
          categoria: c.categoria,
        }),
        alerta_semanal: tieneAlertaSemanal(c.categoria, c.prox_alerta),
      }))

      items.sort(compararUrgencia)
      if (vigente) setCuentas(items)
    }

    async function cargarStatsSupervision() {
      const { data, error } = await supabase
        .rpc("get_cuentas_supervision")

      if (error) { console.error("get_cuentas_supervision:", error); throw new Error("No se pudo cargar el tablero") }

      let conciliadas = 0, vencidas = 0, pendientes = 0, alertas = 0

      for (const c of data ?? []) {
        const estado = calcularEstado({
          ultima_conciliacion: c.ultima_created_at ?? null,
          prox_conciliacion: c.prox_conciliacion,
          categoria: c.categoria,
        })
        if (estado === "conciliada") conciliadas++
        else if (estado === "vencida") vencidas++
        else pendientes++
        if (tieneAlertaSemanal(c.categoria, c.prox_alerta)) alertas++
      }

      if (vigente) setStatsSuper({
        total: data?.length ?? 0,
        conciliadas, vencidas, pendientes, alertas,
      })
    }

    // B: cargar conciliaciones cerradas esperando aprobación, ordenadas por antigüedad
    async function cargarPendientesAprobacion() {
      const { data, error } = await supabase
        .from("conciliaciones")
        .select("id, periodo_label, cerrado_fecha, diferencia_final_ars, contrapartes(nombre)")
        .eq("estado", "cerrado_operativo")
        .order("cerrado_fecha", { ascending: true }) // más antiguas primero
        .limit(20)

      if (error) { throw new Error("No se pudo cargar el tablero") }
      if (vigente) setPendientesAprobacion(
        (data ?? []).map((c: any) => ({
          id: c.id,
          contraparte_nombre: c.contrapartes?.nombre ?? "—",
          periodo_label: c.periodo_label,
          cerrado_fecha: c.cerrado_fecha,
          diferencia_final_ars: c.diferencia_final_ars,
        }))
      )
    }

    async function cargar() {
      try {
        const { data: { user } } = await supabase.auth.getUser()
        if (!vigente) return
        if (!user) { setLoadError(true); return }

        const { data: u, error: errUsuario } = await supabase
          .from("usuarios")
          .select("nombre, rol")
          .eq("id", user.id)
          .maybeSingle()

        if (!vigente) return
        if (errUsuario) { console.error("[home] error al leer usuario:", errUsuario); setLoadError(true); return }
        if (!u) { console.error("[home] no se encontró la fila del usuario", user.id); setLoadError(true); return }

        if (!["operativo", "supervisor", "admin"].includes(u.rol)) { setLoadError(true); return }
        setNombre(u.nombre)
        setRol(u.rol as Rol)
        setUsuarioId(user.id)

        if (u.rol === "operativo") {
          await cargarCuentasOperativo(user.id)
        } else {
          await Promise.all([
            cargarStatsSupervision(),
            cargarPendientesAprobacion(),
          ])
        }
      } catch (e) {
        console.error("[home] error inesperado al cargar:", e)
        if (vigente) setLoadError(true)
      } finally {
        if (vigente) setLoading(false)
      }
    }
    void cargar()
    return () => { vigente = false }
  }, [])

  const pct = statsSuper.total > 0
    ? Math.round((statsSuper.conciliadas / statsSuper.total) * 100) : 0

  const hoy = new Date()
  const mesLabel = hoy.toLocaleString("es-AR", { month: "long", year: "numeric" })

  if (loading) {
    return <div className="text-sm text-ink-400 text-center py-16">Cargando…</div>
  }

  if (loadError || !rol) {
    return <div className="p-6"><div className="card space-y-3" role="alert"><h1 className="h-section">No pudimos cargar el tablero</h1><p className="text-sm text-ink-600">No se puede confirmar el estado de tus cuentas. Intentá nuevamente.</p><button className="btn btn-primary" onClick={() => window.location.reload()}>Reintentar</button></div></div>
  }

  // ══════════════════════════════════════════════
  // VISTA OPERATIVO — Cola de trabajo priorizada
  // ══════════════════════════════════════════════
  if (rol === "operativo") {
    const vencidas   = cuentas.filter(c => c.estado === "vencida")
    const pendientes = cuentas.filter(c => c.estado === "pendiente")
    const sinIniciar = cuentas.filter(c => c.estado === "sin_iniciar")
    const conciliadas = cuentas.filter(c => c.estado === "conciliada")
    const urgentes = cuentas.filter(c => c.estado !== "conciliada")

    return (
      <div className="px-6 py-6 space-y-6">

        {/* Saludo */}
        <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-3 border-b border-ink-200 pb-6">
          <div>
            <div className="text-2xs uppercase tracking-[0.2em] text-ink-500 mb-2">
              {mesLabel}
            </div>
            <h1 className="h-page">Hola, {nombre.split(" ")[0]} 👋</h1>
            <p className="text-ink-600 mt-1 text-sm">
              {urgentes.length > 0
                ? `Tenés ${urgentes.length} cuenta${urgentes.length > 1 ? "s" : ""} para atender.`
                : "Todas tus cuentas están al día. 🎉"
              }
            </p>
          </div>
          <Link href="/nueva" className="btn btn-primary">
            <Plus size={14} /> Nueva conciliación
          </Link>
        </div>

        {/* Stats */}
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
          <StatCard label="Mis cuentas" value={cuentas.length} icon={<Building2 size={13} />} />
          <StatCard label="Conciliadas" value={conciliadas.length} icon={<CheckCircle2 size={13} />} variant="ok" />
          <StatCard label="Vencidas" value={vencidas.length} icon={<AlertCircle size={13} />} variant={vencidas.length > 0 ? "danger" : undefined} />
          <StatCard label="Alertas semanales" value={cuentas.filter(c => c.alerta_semanal).length} icon={<Bell size={13} />} variant={cuentas.filter(c => c.alerta_semanal).length > 0 ? "warn" : undefined} />
        </div>

        {/* A: Cola priorizada — Vencidas primero */}
        {vencidas.length > 0 && (
          <GrupoCuentas
            titulo="🔴 Vencidas — urgente"
            subtitulo="El plazo ya pasó sin conciliar"
            cuentas={vencidas}
            rol={rol}
          />
        )}

        {pendientes.length > 0 && (
          <GrupoCuentas
            titulo="🟡 Pendientes"
            subtitulo="Vencen próximamente"
            cuentas={pendientes}
            rol={rol}
          />
        )}

        {sinIniciar.length > 0 && (
          <GrupoCuentas
            titulo="⚪ Sin iniciar"
            subtitulo="Nunca tuvieron conciliación"
            cuentas={sinIniciar}
            rol={rol}
          />
        )}

        {/* Conciliadas al final */}
        {conciliadas.length > 0 && (
          <GrupoCuentas
            titulo="✅ Conciliadas este mes"
            cuentas={conciliadas}
            rol={rol}
          />
        )}

        {/* Sin cuentas asignadas */}
        {cuentas.length === 0 && (
          <div className="card text-center py-12">
            <Building2 size={28} className="mx-auto text-ink-300 mb-3" />
            <div className="text-base font-semibold">Sin cuentas asignadas</div>
            <p className="text-xs text-ink-500 mt-1">
              Tu supervisor todavía no te asignó ninguna cuenta para conciliar.
            </p>
          </div>
        )}

      </div>
    )
  }

  // ══════════════════════════════════════════════
  // VISTA SUPERVISOR / ADMIN — con SLA aprobación
  // ══════════════════════════════════════════════
  return (
    <div className="px-6 py-6 space-y-6">

      {/* Saludo */}
      <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-3 border-b border-ink-200 pb-6">
        <div>
          <div className="text-2xs uppercase tracking-[0.2em] text-ink-500 mb-2">
            {mesLabel}
          </div>
          <h1 className="h-page">Hola, {nombre.split(" ")[0]} 👋</h1>
          <p className="text-ink-600 mt-1 text-sm">
            Resumen del cierre mensual de tu organización
          </p>
        </div>
        <Link href="/supervisor" className="btn btn-primary">
          Ver tablero completo →
        </Link>
      </div>

      {/* KPIs del mes */}
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        <StatCard label="Conciliadas" value={statsSuper.conciliadas} icon={<CheckCircle2 size={13} />} variant="ok" />
        <StatCard label="Vencidas" value={statsSuper.vencidas} icon={<AlertCircle size={13} />} variant={statsSuper.vencidas > 0 ? "danger" : undefined} />
        <StatCard label="Pendientes" value={statsSuper.pendientes} icon={<Clock size={13} />} variant={statsSuper.pendientes > 0 ? "warn" : undefined} />
        <StatCard label="Alertas Cat. A" value={statsSuper.alertas} icon={<Bell size={13} />} variant={statsSuper.alertas > 0 ? "warn" : undefined} />
      </div>

      {/* Avance del mes */}
      <div className="panel p-5">
        <div className="flex items-center justify-between mb-3">
          <div>
            <div className="text-sm font-semibold">Avance del mes</div>
            <div className="text-2xs text-ink-400 mt-0.5">
              {statsSuper.conciliadas} de {statsSuper.total} cuentas conciliadas
            </div>
          </div>
          <div className="text-2xl font-bold num text-accent">
            {pct}<span className="text-base font-normal text-ink-400">%</span>
          </div>
        </div>
        <div className="h-2 bg-ink-100 rounded-full overflow-hidden">
          <div
            className="h-full bg-ok rounded-full transition-all duration-700"
            style={{ width: `${pct}%` }}
          />
        </div>
      </div>

      {/* Alertas de vencidas */}
      {statsSuper.vencidas > 0 && (
        <div className="flex items-center gap-3 bg-danger-light border border-danger/20 px-4 py-3 text-sm">
          <AlertCircle size={16} className="text-danger flex-shrink-0" />
          <span>
            <strong className="text-danger">{statsSuper.vencidas} cuenta{statsSuper.vencidas > 1 ? "s" : ""} vencida{statsSuper.vencidas > 1 ? "s" : ""}</strong>
            {" "}sin conciliar.{" "}
            <Link href="/supervisor" className="underline text-danger">Ver en el tablero →</Link>
          </span>
        </div>
      )}

      {/* B: Cola de aprobaciones con SLA */}
      {pendientesAprobacion.length > 0 && (
        <div className="space-y-3">
          <div className="flex items-center justify-between">
            <div className="text-sm font-semibold text-ink-700 flex items-center gap-2">
              <Timer size={15} className="text-warn" />
              Esperando tu aprobación
              <span className="text-2xs font-normal bg-warn-light text-warn px-2 py-0.5 rounded-full">
                {pendientesAprobacion.length === 20 ? "20+" : pendientesAprobacion.length}
              </span>
            </div>
            <Link href="/supervisor" className="text-2xs text-ink-400 hover:text-accent">
              Ver todas →
            </Link>
          </div>
          <div className="panel divide-y divide-ink-100">
            {pendientesAprobacion.map(conc => {
              const diasEspera = conc.cerrado_fecha
                ? Math.floor((Date.now() - new Date(conc.cerrado_fecha).getTime()) / 86400000)
                : null
              const slaColor = diasEspera === null ? "text-ink-400"
                : diasEspera >= 3 ? "text-danger"
                : diasEspera >= 1 ? "text-warn"
                : "text-ok"
              const slaBg = diasEspera === null ? "bg-ink-50"
                : diasEspera >= 3 ? "bg-danger-light"
                : diasEspera >= 1 ? "bg-warn-light"
                : "bg-ok-light"
              const { cero: difOk, texto: difTexto } = presentarDiferencia(conc.diferencia_final_ars)

              return (
                <Link
                  key={conc.id}
                  href={`/conciliaciones/${conc.id}`}
                  className="flex items-center justify-between px-4 py-3 hover:bg-ink-50 transition-colors group"
                >
                  <div className="flex items-center gap-3 flex-1 min-w-0">
                    {/* Semáforo de SLA */}
                    <div className={`w-2 h-2 rounded-full flex-shrink-0 ${
                      diasEspera === null ? "bg-ink-300"
                      : diasEspera >= 3 ? "bg-danger"
                      : diasEspera >= 1 ? "bg-warn"
                      : "bg-ok"
                    }`} />
                    <div className="min-w-0">
                      <div className="text-sm font-semibold truncate">{conc.contraparte_nombre}</div>
                      <div className="text-2xs text-ink-400 mt-0.5">
                        {conc.periodo_label ?? "—"}
                        {conc.cerrado_fecha && (
                          <span className="ml-2">
                            Cerrada el {new Date(conc.cerrado_fecha).toLocaleDateString("es-AR")}
                          </span>
                        )}
                      </div>
                    </div>
                  </div>
                  <div className="flex items-center gap-3 flex-shrink-0">
                    {/* Diferencia */}
                    <div className="text-right hidden md:block">
                      <div className="text-2xs text-ink-400">Diferencia</div>
                      <div className={`text-xs font-mono font-semibold ${difOk ? "text-ok" : "text-warn"}`}>
                        {difTexto}
                      </div>
                    </div>
                    {/* Badge de días en espera */}
                    <span className={`text-2xs font-semibold px-2 py-0.5 rounded-full ${slaBg} ${slaColor}`}>
                      {diasEspera === null ? "—"
                        : diasEspera === 0 ? "Hoy"
                        : diasEspera === 1 ? "1 día"
                        : `${diasEspera} días`}
                    </span>
                    <ArrowRight size={13} className="text-ink-300 group-hover:text-accent transition-colors" />
                  </div>
                </Link>
              )
            })}
          </div>
          <p className="text-2xs text-ink-400 pl-1">
            Verde = cerrada hoy · Naranja = 1–2 días · Rojo = 3+ días sin aprobar
          </p>
        </div>
      )}

      {/* Links rápidos */}
      <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
        <QuickLink href="/supervisor" icon={<TrendingUp size={18} />} label="Tablero" desc="Estado de cuentas" />
        <QuickLink href="/plantillas" icon={<Building2 size={18} />} label="Cuentas" desc="ABM y plantillas" />
        <QuickLink href="/usuarios" icon={<Users size={18} />} label="Usuarios" desc="Gestión de accesos" />
        <QuickLink href="/tipos-cambio" icon={<Calendar size={18} />} label="Tipo de cambio" desc="TC por período" />
      </div>

    </div>
  )
}

// ── Sub-grupo de cuentas para la cola priorizada ──
function GrupoCuentas({ titulo, subtitulo, cuentas, rol }: {
  titulo: string
  subtitulo?: string
  cuentas: CuentaOperativo[]
  rol: Rol
}) {
  return (
    <div className="space-y-2">
      <div>
        <div className="text-sm font-semibold text-ink-700">{titulo}</div>
        {subtitulo && <div className="text-2xs text-ink-400 mt-0.5">{subtitulo}</div>}
      </div>
      <div className="panel divide-y divide-ink-100">
        {cuentas.map(c => <CuentaRow key={c.id} c={c} rol={rol} />)}
      </div>
    </div>
  )
}

function CuentaRow({ c, rol }: { c: CuentaOperativo; rol: Rol }) {
  const dif = c.ultima_conc?.diferencia_final_ars ?? null
  const { cero: difOk, texto: difTexto } = presentarDiferencia(dif)

  // Días para vencer (negativo = ya venció)
  const hoy0 = new Date(); hoy0.setHours(0, 0, 0, 0)
  const diasParaVencer = c.prox_conciliacion
    ? Math.ceil((new Date(c.prox_conciliacion).getTime() - hoy0.getTime()) / 86400000)
    : null

  const estadoCalendario: Record<string, { color: string; dot: string; label: string }> = {
    conciliada:  { color: "bg-ok-light text-ok",        dot: "bg-ok",      label: "Conciliada"  },
    pendiente:   { color: "bg-warn-light text-warn",    dot: "bg-warn",    label: "Pendiente"   },
    vencida:     { color: "bg-danger-light text-danger", dot: "bg-danger", label: "Vencida"     },
    sin_iniciar: { color: "bg-ink-100 text-ink-500",    dot: "bg-ink-300", label: "Sin iniciar" },
  }

  const estadoCierreConfig: Record<string, { color: string; dot: string; label: string; prioridad: boolean }> = {
    borrador:          { color: "bg-ink-100 text-ink-500",     dot: "bg-ink-300", label: "Borrador",         prioridad: true  },
    en_proceso:        { color: "bg-info-light text-info",     dot: "bg-info",    label: "En proceso",       prioridad: true  },
    finalizada:        { color: "bg-warn-light text-warn",     dot: "bg-warn",    label: "Por cerrar",       prioridad: true  },
    cerrado_operativo: { color: "bg-warn-light text-warn",     dot: "bg-warn",    label: "Pdte. aprobación", prioridad: true  },
    reabierto:         { color: "bg-danger-light text-danger", dot: "bg-danger",  label: "Reabierta",        prioridad: true  },
    aprobado:          { color: "bg-ok-light text-ok",         dot: "bg-ok",      label: "Aprobada",         prioridad: false },
  }

  const estadoCierre = c.ultima_conc?.estado ?? null
  const cierreCfg = estadoCierre ? estadoCierreConfig[estadoCierre] : null
  const badgeUnificado = cierreCfg?.prioridad ? cierreCfg : estadoCalendario[c.estado]
  const dotColor = estadoCalendario[c.estado]?.dot ?? "bg-ink-300"

  const esSupervisor = rol === "supervisor" || rol === "admin"
  const puedeNuevaConc = !c.ultima_conc || c.estado !== "conciliada"
  const puedeCerrar = c.ultima_conc && (
    estadoCierre === "en_proceso" || estadoCierre === "borrador" ||
    estadoCierre === "finalizada" || estadoCierre === "reabierto"
  )
  const puedeAprobar = esSupervisor && c.ultima_conc && estadoCierre === "cerrado_operativo"

  return (
    <div className="flex items-center px-4 py-3 hover:bg-ink-50 transition-colors group">
      <div className={`w-1 self-stretch rounded-full mr-3 flex-shrink-0 ${dotColor}`} />

      <Link
        href={c.ultima_conc ? `/conciliaciones/${c.ultima_conc.id}` : `/nueva?contraparte=${c.id}`}
        className="flex items-center gap-3 flex-1 min-w-0"
      >
        <div className="flex-1 min-w-0">
          <div className="flex items-center gap-2">
            <span className="text-sm font-semibold truncate">{c.nombre}</span>
            {c.alerta_semanal && <Bell size={11} className="text-warn flex-shrink-0" />}
          </div>
          <div className="text-2xs text-ink-500 flex items-center gap-3 mt-0.5">
            {c.cuit && <span className="font-mono">{c.cuit}</span>}
            {c.sociedad && <span>{c.sociedad}</span>}
            {/* A: días para vencer / vencido hace N días */}
            {diasParaVencer !== null && (
              <span className={
                diasParaVencer < 0 ? "text-danger font-semibold" :
                diasParaVencer <= 3 ? "text-warn font-semibold" :
                "text-ink-400"
              }>
                {diasParaVencer < 0
                  ? `Venció hace ${Math.abs(diasParaVencer)} día${Math.abs(diasParaVencer) !== 1 ? "s" : ""}`
                  : diasParaVencer === 0 ? "Vence hoy"
                  : `Vence en ${diasParaVencer} día${diasParaVencer !== 1 ? "s" : ""}`}
              </span>
            )}
            {c.ultima_conc?.periodo_label && (
              <span>Última: {c.ultima_conc.periodo_label}</span>
            )}
          </div>
        </div>
      </Link>

      {/* Categoría y diferencia */}
      <div className="hidden md:flex items-center gap-4 px-4">
        {c.categoria && <CategoriaBadge categoria={c.categoria} />}
        {c.ultima_conc && (
          <div className="text-right">
            <div className="text-2xs text-ink-400">Diferencia</div>
            <div className={`text-xs font-mono font-semibold ${difOk ? "text-ok" : "text-warn"}`}>
              {difTexto}
            </div>
          </div>
        )}
      </div>

      {/* Badge unificado */}
      <span className={`text-2xs font-semibold inline-flex items-center gap-1.5 px-2 py-0.5 rounded-full mr-2 ${badgeUnificado.color}`}>
        <span className={`w-1.5 h-1.5 rounded-full ${badgeUnificado.dot}`} />
        {badgeUnificado.label}
      </span>

      {/* Botones de acción */}
      <div className="flex items-center gap-1.5 flex-shrink-0">
        {puedeNuevaConc && (
          <Link href={`/nueva?contraparte=${c.id}`} className="btn btn-secondary py-1 px-2 text-2xs" onClick={e => e.stopPropagation()}>
            + Conciliar
          </Link>
        )}
        {puedeCerrar && (
          <Link href={`/conciliaciones/${c.ultima_conc!.id}`} className="btn btn-secondary py-1 px-2 text-2xs text-warn border-warn/30" onClick={e => e.stopPropagation()}>
            Cerrar →
          </Link>
        )}
        {puedeAprobar && (
          <Link href={`/conciliaciones/${c.ultima_conc!.id}`} className="btn btn-secondary py-1 px-2 text-2xs text-ok border-ok/30" onClick={e => e.stopPropagation()}>
            Aprobar →
          </Link>
        )}
      </div>
    </div>
  )
}

function StatCard({ label, value, icon, variant }: {
  label: string; value: number; icon: React.ReactNode
  variant?: "ok" | "warn" | "danger"
}) {
  const colorCls = variant === "ok" ? "text-ok" : variant === "warn" ? "text-warn" : variant === "danger" ? "text-danger" : "text-ink-700"
  return (
    <div className="panel p-4">
      <div className={`flex items-center gap-1.5 text-2xs uppercase tracking-wider ${colorCls}`}>
        {icon} {label}
      </div>
      <div className={`text-2xl font-semibold mt-1 num ${colorCls}`}>{value}</div>
    </div>
  )
}

function QuickLink({ href, icon, label, desc }: {
  href: string; icon: React.ReactNode; label: string; desc: string
}) {
  return (
    <Link href={href} className="panel p-4 hover:bg-ink-50 transition-colors group flex items-center gap-3">
      <div className="w-9 h-9 bg-accent-light flex items-center justify-center text-accent flex-shrink-0 group-hover:bg-accent group-hover:text-white transition-colors">
        {icon}
      </div>
      <div>
        <div className="text-sm font-semibold">{label}</div>
        <div className="text-2xs text-ink-400">{desc}</div>
      </div>
    </Link>
  )
}
