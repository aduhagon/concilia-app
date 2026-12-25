"use client"

export const dynamic = "force-dynamic"

import { useEffect, useState, useRef } from "react"
import { currentSignature, transitionPermissions } from "@/lib/d002-transition-ui"
import { controlGuardado, siguienteAccion, esExcepcion, importeInformado } from "@/lib/d004-revision"
import { leerPaginas } from "@/lib/d004-paginacion"
import { useParams } from "next/navigation"
import Link from "next/link"
import { supabase } from "@/lib/supabase-client"
import type { AjusteManual, MovimientoResultado, StatusPendiente } from "@/types"
import { STATUS_LABELS } from "@/types"
import { categoriaGuardada, claveCategoriaGuardada } from "@/lib/clasificacion-pendientes"
import { ArrowLeft, CheckCircle2, AlertCircle, FileSpreadsheet, Calendar, User, Lock, Unlock, ChevronDown, History, Printer, Shield, KeyRound, ArrowRight } from "lucide-react"
import { useToast } from "@/components/Toast"

type Conciliacion = {
  id: string
  usuario_id: string | null
  periodo_label: string | null
  saldo_inicial_compania_ars: number
  saldo_inicial_compania_usd: number
  saldo_inicial_contraparte_ars: number
  saldo_inicial_contraparte_usd: number
  saldo_final_compania_ars: number | null
  saldo_final_compania_usd: number | null
  saldo_final_contraparte_ars: number | null
  saldo_final_contraparte_usd: number | null
  tc_cierre: number | null
  diferencia_final_ars: number | null
  ajustes_manuales: AjusteManual[]
  clasificacion_pendientes: Record<string, StatusPendiente>
  firmado_por: string | null
  firmado_fecha: string | null
  estado: string
  cerrado_por: string | null
  cerrado_fecha: string | null
  aprobado_por: string | null
  aprobado_fecha: string | null
  reabierto_por: string | null
  reabierto_fecha: string | null
  observacion_cierre: string | null
  observacion_aprobacion: string | null
  created_at: string
  contrapartes: { nombre: string } | null
  cuentas_proveedor: { cuenta_interna: string; sociedades: { nombre: string } | null } | null
}

type HistorialItem = {
  id: string
  usuario_id: string | null
  estado_anterior: string | null
  estado_nuevo: string
  accion: string
  observacion: string | null
  created_at: string
  usuarios: { nombre: string } | null
}

type MovGuardado = {
  id: string
  origen: "compania" | "contraparte"
  fecha: string | null
  tipo_original: string
  comprobante_raw: string
  clave_calculada: string | null
  importe_ars: number
  importe_usd: number
  moneda: string | null
  estado_conciliacion: string
}

export default function DetalleConciliacionPage() {
  const params = useParams<{ id: string }>()
  const [c, setC] = useState<Conciliacion | null>(null)
  const [movimientosGuardados, setMovimientosGuardados] = useState<MovGuardado[]>([])
  const [lecturaCompleta, setLecturaCompleta] = useState(false)
  const [loading, setLoading] = useState(true)
  const [historial, setHistorial] = useState<HistorialItem[]>([])
  const [usuarioActual, setUsuarioActual] = useState<{ id: string; rol: string; nombre: string; grupo_id: string; activo: boolean; primer_login: boolean } | null>(null)
  const [mostrarHistorial, setMostrarHistorial] = useState(false)
  const [mostrarModalCierre, setMostrarModalCierre] = useState(false)
  const [mostrarModalAprobacion, setMostrarModalAprobacion] = useState(false)
  const [mostrarModalReapertura, setMostrarModalReapertura] = useState(false)
  const [bannerConfirmacion, setBannerConfirmacion] = useState<{
    tipo: "cierre" | "aprobacion" | "reapertura"
    nombreContraparte: string
  } | null>(null)
  const toast = useToast()
  const [observacion, setObservacion] = useState("")
  const [causaReapertura, setCausaReapertura] = useState("")
  const [accionando, setAccionando] = useState(false)
  const actionLock = useRef(false)
  const [generandoPDF, setGenerandoPDF] = useState(false)
  const [password, setPassword] = useState("")
  const [errorPassword, setErrorPassword] = useState<string | null>(null)
  const [firmas, setFirmas] = useState<{ tipo_firma: string; hash_contenido: string; firmado_en: string; usuario_id: string; usuario_nombre: string | null }[]>([])
  const [matchesAgrupados, setMatchesAgrupados] = useState<{
    id: string
    tipo: string
    movs_lado_n: string[]
    mov_lado_1: string
    total_lado_n_ars: number
    total_lado_n_usd: number
    importe_lado_1_ars: number
    importe_lado_1_usd: number
    diferencia_ars: number
    diferencia_usd: number
    score_confianza: number
    estado: string
  }[]>([])
  const [movsDeAgrupados, setMovsDeAgrupados] = useState<Record<string, {
    fecha: string | null
    tipo_original: string
    comprobante_raw: string
    importe_ars: number
    importe_usd: number
    origen: string
  }>>({})
  const [grupoConfig, setGrupoConfig] = useState<{ logo_url: string | null; nombre_display: string | null; color_primario: string }>({ logo_url: null, nombre_display: null, color_primario: "#1E3A5F" })
  const [clavesAnteriores, setClavesAnteriores] = useState<Record<string, string>>({})
  const [reclamosActivos, setReclamosActivos] = useState<Record<string, string>>({}) // movimiento_id → reclamo id
  const [modalReclamo, setModalReclamo] = useState<{ movId: string; comprobante: string; importe: number } | null>(null)
  const [reclamoDesc, setReclamoDesc] = useState("")
  const [reclamoFecha, setReclamoFecha] = useState("")
  const [reclamoPrioridad, setReclamoPrioridad] = useState("normal")
  const [guardandoReclamo, setGuardandoReclamo] = useState(false)

  useEffect(() => {
    async function cargar() {
      const { data: cab } = await supabase
        .from("conciliaciones")
        .select("*, contrapartes(nombre), cuentas_proveedor(cuenta_interna, sociedades(nombre))")
        .eq("id", params.id)
        .single()

      const lectura = await leerPaginas<MovGuardado>(async (desde,hasta)=>{
        const {data,error,count}=await supabase.from("movimientos").select("*",{count:"exact"}).eq("conciliacion_id",params.id).order("id",{ascending:true}).range(desde,hasta)
        return {data:data as MovGuardado[]|null,error,count}
      })

      // Cargar claves del período anterior para detectar arrastres
      const concActual = cab as any
      const contraparteId = concActual?.contraparte_id
      const periodoLabelActual = concActual?.periodo_label
      let clavesAnteriores: Record<string, string> = {} // clave_calculada → periodo_label anterior

      if (contraparteId) {
        const { data: concAnterior } = await supabase
          .from("conciliaciones")
          .select("id, periodo_label")
          .eq("contraparte_id", contraparteId)
          .eq("estado", "aprobado")
          .neq("id", params.id)
          .order("created_at", { ascending: false })
          .limit(1)
          .maybeSingle()

        if (concAnterior) {
          const { data: movsAnteriores } = await supabase
            .from("movimientos")
            .select("clave_calculada")
            .eq("conciliacion_id", concAnterior.id)
            .neq("estado_conciliacion", "conciliado")
            .not("clave_calculada", "is", null)
          const periodoAnteriorLabel = concAnterior.periodo_label ?? "período anterior"
          for (const m of movsAnteriores ?? []) {
            if (m.clave_calculada) clavesAnteriores[m.clave_calculada] = periodoAnteriorLabel
          }
        }
      }

      const { data: hist } = await supabase
        .from("conciliacion_historial")
        .select("id, usuario_id, estado_anterior, estado_nuevo, accion, observacion, created_at, usuarios(nombre)")
        .eq("conciliacion_id", params.id)
        .order("created_at", { ascending: false })

      const { data: { user } } = await supabase.auth.getUser()
      if (user) {
        const { data: u } = await supabase
          .from("usuarios")
          .select("id, rol, nombre, grupo_id, activo, primer_login")
          .eq("id", user.id)
          .maybeSingle()
        if (u) {
          setUsuarioActual(u)

          const { data: cfg } = await supabase
            .from("grupos_config")
            .select("logo_url, nombre_display, color_primario")
            .eq("grupo_id", u.grupo_id)
            .maybeSingle()
          if (cfg) setGrupoConfig(cfg)
        }
      }

      const { data: agrupadosData } = await supabase
        .from("matches_agrupados")
        .select("id, tipo, movs_lado_n, mov_lado_1, total_lado_n_ars, total_lado_n_usd, importe_lado_1_ars, importe_lado_1_usd, diferencia_ars, diferencia_usd, score_confianza, estado")
        .eq("conciliacion_id", params.id)
        .eq("estado", "aceptado")
      if (agrupadosData && agrupadosData.length > 0) {
        setMatchesAgrupados(agrupadosData)
        const allMovIds: string[] = []
        for (const ma of agrupadosData) {
          allMovIds.push(...ma.movs_lado_n, ma.mov_lado_1)
        }
        const { data: movsData } = await supabase
          .from("movimientos")
          .select("id, fecha, tipo_original, comprobante_raw, importe_ars, importe_usd, origen")
          .in("id", allMovIds)
        const movsMap: Record<string, any> = {}
        for (const m of movsData ?? []) movsMap[m.id] = m
        setMovsDeAgrupados(movsMap)
      }

      const { data: firmasData } = await supabase
        .from("firmas_conciliacion")
        .select("tipo_firma, hash_contenido, firmado_en, usuario_id")
        .eq("conciliacion_id", params.id)
        .order("firmado_en", { ascending: true })
      if (firmasData && firmasData.length > 0) {
        const firmaUserIds = Array.from(new Set(firmasData.map(f => f.usuario_id)))
        const { data: usersFirmas } = await supabase
          .from("usuarios")
          .select("id, nombre")
          .in("id", firmaUserIds)
        const nombresPorId: Record<string, string> = {}
        for (const u of usersFirmas ?? []) nombresPorId[u.id] = u.nombre
        setFirmas(firmasData.map(f => ({
          tipo_firma: f.tipo_firma,
          hash_contenido: f.hash_contenido,
          firmado_en: f.firmado_en,
          usuario_id: f.usuario_id,
          usuario_nombre: nombresPorId[f.usuario_id] ?? null,
        })))
      }

      setC(cab as unknown as Conciliacion)
      setMovimientosGuardados(lectura.rows)
      setLecturaCompleta(lectura.complete)
      setHistorial((hist ?? []) as unknown as HistorialItem[])
      setClavesAnteriores(clavesAnteriores)

      // Cargar reclamos activos de esta conciliación
      const { data: reclamosData } = await supabase
        .from("reclamos")
        .select("id, movimiento_id")
        .eq("conciliacion_id", params.id)
        .in("estado", ["abierto", "en_seguimiento"])
      const reclamosMap: Record<string, string> = {}
      for (const r of reclamosData ?? []) {
        if (r.movimiento_id) reclamosMap[r.movimiento_id] = r.id
      }
      setReclamosActivos(reclamosMap)

      setLoading(false)
    }
    cargar()
  }, [params.id])

  async function ejecutarAccion(accion: "cerrado_operativo" | "aprobado" | "reabierto") {
    if (!c || !usuarioActual || accionando || actionLock.current) return
    const permisos = transitionPermissions(usuarioActual, c)
    if (!(accion === "cerrado_operativo" ? permisos.close : accion === "aprobado" ? permisos.approve : permisos.reopen)) return
    if (!password) { setErrorPassword("Debés ingresar tu contraseña"); return }
    if (accion === "reabierto" && !causaReapertura) return
    setErrorPassword(null)
    actionLock.current = true
    setAccionando(true)
    const motivo = accion === "reabierto"
      ? [causaReapertura, observacion.trim()].filter(Boolean).join(": ")
      : observacion.trim()
    try {
      const { data: { session } } = await supabase.auth.getSession()
      if (!session?.access_token) {
        setErrorPassword("Sesión vencida. Volvé a iniciar sesión.")
        return
      }
      const response = await fetch("/api/conciliaciones/transicion", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: "Bearer " + session.access_token },
        body: JSON.stringify({ id: c.id, accion, password, observacion: motivo }),
        cache: "no-store",
        redirect: "error",
      })
      const payload = await response.json().catch(() => null)
      if (!response.ok || payload?.ok !== true) {
        if (response.status === 401 || payload?.code === "CREDENTIALS") setErrorPassword("No se pudo validar tu identidad o contraseña")
        else if (response.status === 403) toast.show("El estado o tus permisos no permiten esta acción. Actualizá la pantalla.", "error")
        else toast.show("No se pudo completar la transición. Actualizá la pantalla antes de reintentar.", "error")
        return
      }
      // D005 notification trigger is part of the authorized database transaction.
      // Reload the authoritative state, including new signatures and history.
      window.location.reload()
    } catch {
      toast.show("No se pudo confirmar el resultado. Actualizá la pantalla antes de reintentar.", "error")
    } finally {
      setPassword("")
      actionLock.current = false
      setAccionando(false)
    }
  }

  async function crearReclamo() {
    if (!modalReclamo || !c || !usuarioActual) return
    setGuardandoReclamo(true)
    try {
      const { data: nuevo } = await supabase
        .from("reclamos")
        .insert({
          grupo_id: usuarioActual.grupo_id,
          conciliacion_id: c.id,
          movimiento_id: modalReclamo.movId,
          contraparte_id: (c as any).contrapartes?.id ?? c.id,
          descripcion: reclamoDesc,
          importe_ars: modalReclamo.importe,
          fecha_limite: reclamoFecha || null,
          prioridad: reclamoPrioridad,
          estado: "abierto",
          creado_por: usuarioActual.id,
        })
        .select("id")
        .single()

      if (nuevo) {
        setReclamosActivos(prev => ({ ...prev, [modalReclamo.movId]: nuevo.id }))
        toast.show("Reclamo registrado", "ok")
      }
    } catch (e) {
      toast.show("Error al registrar reclamo", "error")
    } finally {
      setGuardandoReclamo(false)
      setModalReclamo(null)
      setReclamoDesc("")
      setReclamoFecha("")
      setReclamoPrioridad("normal")
    }
  }

  if (loading) return <div className="text-sm text-ink-400 text-center py-8">Cargando...</div>
  if (!c) return <div className="text-sm text-error text-center py-8">No se encontró la conciliación</div>

  const BANNER_CONFIG = {
    cierre: {
      color: "bg-ok-light border-ok/30",
      iconColor: "text-ok",
      titulo: "Conciliación cerrada y firmada",
      mensaje: "Quedó registrada con tu confirmación electrónica autenticada. El supervisor debe revisarla y aprobarla para dar el proceso por finalizado.",
      cta: null,
      ctaLabel: null,
    },
    aprobacion: {
      color: "bg-ok-light border-ok/30",
      iconColor: "text-ok",
      titulo: "Conciliación aprobada",
      mensaje: "Fue aprobada con tu confirmación electrónica autenticada. El proceso de este período está completo.",
      cta: "/supervisor",
      ctaLabel: "Volver al tablero →",
    },
    reapertura: {
      color: "bg-warn-light border-warn/30",
      iconColor: "text-warn",
      titulo: "Conciliación reabierta",
      mensaje: "El ciclo anterior queda histórico. La edición de una conciliación reabierta aún no está habilitada en esta versión.",
      cta: null,
      ctaLabel: null,
    },
  }

  const pendientes = movimientosGuardados.filter(esExcepcion)
  const grupos = agruparPorStatus(pendientes)
  const control = controlGuardado(c,movimientosGuardados,lecturaCompleta)
  const dif = control.ars
  const ok = control.ok
  const proxima = siguienteAccion(usuarioActual,c)
  const cierreVigente = currentSignature(firmas, c, "cierre_operativo")
  const aprobacionVigente = currentSignature(firmas, c, "aprobacion_supervisor")
  const nombreCierre = cierreVigente?.usuario_nombre ?? (!c.reabierto_fecha && ["cerrado_operativo","aprobado"].includes(c.estado) ? c.firmado_por : null) ?? "—"
  const nombreAprobacion = aprobacionVigente?.usuario_nombre ?? (!c.reabierto_fecha && c.estado === "aprobado" && c.aprobado_por && !/^[0-9a-f-]{36}$/i.test(c.aprobado_por) ? c.aprobado_por : null) ?? "—"

  async function generarPDF() {
    if (!c || !lecturaCompleta || generandoPDF) return
    setGenerandoPDF(true)
    try {
      const { jsPDF } = await import("jspdf")
      const doc = new jsPDF({ orientation: "portrait", unit: "mm", format: "a4" })

      const W = 210
      const margin = 15
      const colDerecha = W - margin
      let y = 0

      const hexToRgb = (hex: string): [number,number,number] => {
        const r = parseInt(hex.slice(1,3),16)
        const g = parseInt(hex.slice(3,5),16)
        const b = parseInt(hex.slice(5,7),16)
        return [r, g, b]
      }
      const colorPrimario: [number,number,number] = hexToRgb(grupoConfig.color_primario || "#1E3A5F")
      const gris: [number,number,number] = [110, 110, 105]
      const grisClarito: [number,number,number] = [200, 200, 195]
      const verdeOk: [number,number,number] = [26, 122, 74]
      const naranja: [number,number,number] = [212, 88, 10]

      const sociedad = (c as any).cuentas_proveedor?.sociedades?.nombre ?? null
      const cuentaInterna = (c as any).cuentas_proveedor?.cuenta_interna ?? null


      function lineaH(yy: number, color: [number,number,number] = colorPrimario, grosor = 0.3) {
        doc.setDrawColor(...color)
        doc.setLineWidth(grosor)
        doc.line(margin, yy, colDerecha, yy)
      }

      function texto(txt: string, x: number, yy: number, size = 9, bold = false, color: [number,number,number] = [30,30,30], align: "left"|"right"|"center" = "left") {
        doc.setFontSize(size)
        doc.setFont("helvetica", bold ? "bold" : "normal")
        doc.setTextColor(...color)
        doc.text(txt, x, yy, { align })
      }

      function etiqueta(label: string, valor: string, x: number, yy: number, maxW = 55) {
        texto(label.toUpperCase(), x, yy, 6.5, false, [160,155,145])
        const val = doc.splitTextToSize(valor || "—", maxW)
        texto(val[0], x, yy + 4, 8.5, false)
      }

      doc.setFillColor(...colorPrimario)
      doc.rect(0, 0, W, 32, "F")

      if (grupoConfig.logo_url) {
        try {
          const img = new Image()
          img.crossOrigin = "anonymous"
          await new Promise<void>((resolve, reject) => {
            img.onload = () => resolve()
            img.onerror = () => reject()
            img.src = grupoConfig.logo_url!
          })
          const canvas = document.createElement("canvas")
          canvas.width = img.width; canvas.height = img.height
          canvas.getContext("2d")!.drawImage(img, 0, 0)
          doc.addImage(canvas.toDataURL("image/png"), "PNG", margin, 6, 20, 20)
          texto(grupoConfig.nombre_display ?? "Concilia", margin + 23, 13, 13, true, [255,255,255])
          texto("Resumen de conciliación de cuentas corrientes", margin + 23, 19, 8, false, [180,200,225])
        } catch {
          texto(grupoConfig.nombre_display ?? "CONCILIA", margin, 13, 14, true, [255,255,255])
          texto("Resumen de conciliación de cuentas corrientes", margin, 20, 8, false, [180,200,225])
        }
      } else {
        texto(grupoConfig.nombre_display ?? "CONCILIA", margin, 13, 14, true, [255,255,255])
        texto("Resumen de conciliación de cuentas corrientes", margin, 20, 8, false, [180,200,225])
      }

      texto(`N° ${c.id.substring(0,8).toUpperCase()}`, colDerecha, 12, 8, false, [200,215,235], "right")
      const mesAnio = c.periodo_label
        ? c.periodo_label
        : new Date(c.created_at).toLocaleString("es-AR", { month: "long", year: "numeric" })
      texto(mesAnio.toUpperCase(), colDerecha, 19, 8, false, [180,200,225], "right")

      y = 40

      doc.setFillColor(242, 244, 250)
      doc.rect(margin, y, W - margin * 2, 18, "F")
      doc.setDrawColor(...grisClarito)
      doc.setLineWidth(0.3)
      doc.rect(margin, y, W - margin * 2, 18)

      texto(c.contrapartes?.nombre ?? "—", margin + 4, y + 7, 13, true, colorPrimario)

      const subInfo: string[] = []
      if (sociedad) subInfo.push(`Sociedad: ${sociedad}`)
      if (cuentaInterna) subInfo.push(`Cuenta: ${cuentaInterna}`)
      if (!sociedad && !cuentaInterna) subInfo.push("Sin sociedad/cuenta asignada")
      if (c.periodo_label) subInfo.push(`Período: ${c.periodo_label}`)
      texto(subInfo.join("   ·   "), margin + 4, y + 13, 7.5, false, gris)

      if (c.tc_cierre && c.tc_cierre > 0) {
        texto("TC CIERRE", colDerecha - 2, y + 6, 6.5, false, gris, "right")
        texto(`$${c.tc_cierre.toLocaleString("es-AR", { minimumFractionDigits: 2 })}`, colDerecha - 2, y + 12, 9, true, colorPrimario, "right")
      }
      y += 24

      if (y > 235) { doc.addPage(); y = 20 }
      y += 4
      lineaH(y, colorPrimario, 0.6)
      y += 8

      const estadoLabel: Record<string, string> = {
        aprobado: "APROBADA", cerrado_operativo: "CERRADO POR OPERATIVO",
        reabierto: "REABIERTA", finalizada: "FINALIZADA",
        en_proceso: "EN PROCESO", borrador: "BORRADOR",
      }
      const estadoColorMap: Record<string, [number,number,number]> = {
        aprobado: verdeOk, cerrado_operativo: naranja,
        reabierto: [196, 30, 58], finalizada: naranja,
      }
      const eColor = estadoColorMap[c.estado] ?? gris
      doc.setFillColor(...eColor)
      doc.rect(margin, y - 4, 60, 8, "F")
      texto(estadoLabel[c.estado] ?? c.estado.toUpperCase(), margin + 2, y + 0.5, 7, true, [255,255,255])
      y += 8

      const col1 = margin
      const col2 = margin + 58
      const col3 = margin + 116

      etiqueta("Fecha", new Date(c.created_at).toLocaleDateString("es-AR"), col1, y)
      etiqueta("Período", c.periodo_label ?? "—", col2, y)
      etiqueta("Sociedad", sociedad ?? "—", col3, y)
      y += 11

      etiqueta("Conciliado por", nombreCierre, col1, y)
      etiqueta("TC cierre", c.tc_cierre && c.tc_cierre > 0 ? `$${c.tc_cierre.toLocaleString("es-AR")}` : "—", col2, y)
      if (["cerrado_operativo","aprobado"].includes(c.estado) && c.cerrado_fecha) {
        etiqueta("Fecha cierre", new Date(c.cerrado_fecha).toLocaleDateString("es-AR"), col3, y)
      }
      y += 11

      if (c.estado === "aprobado" && c.aprobado_fecha) {
        etiqueta("Aprobado por", nombreAprobacion, col1, y)
        etiqueta("Fecha aprobación", new Date(c.aprobado_fecha).toLocaleDateString("es-AR"), col2, y)
        if (c.observacion_aprobacion) {
          etiqueta("Obs.", c.observacion_aprobacion.substring(0, 40), col3, y)
        }
        y += 14
      }

      if (firmas.length > 0) {
        texto("CONFIRMACIONES ELECTRÓNICAS (HASH DE INTEGRIDAD)", margin, y, 6.5, true, [80, 130, 100])
        y += 5
        for (const f of firmas) {
          if (y > 265) { doc.addPage(); y = 20 }
          const labelFirma = (f.tipo_firma === "cierre_operativo" ? "Cierre" : "Aprobación") + (f === cierreVigente || f === aprobacionVigente ? " vigente" : " histórico")
          doc.setFontSize(6.5)
          doc.setFont("helvetica", "normal")
          doc.setTextColor(80, 80, 80)
          doc.text(`${labelFirma} (${f.usuario_nombre ?? "Usuario"}):`, margin, y)
          doc.setFont("courier", "normal")
          y += 4
          doc.text(f.hash_contenido, margin, y)
          y += 4
        }
        y += 4
      }

      if (y > 220) { doc.addPage(); y = 20 }
      lineaH(y, colorPrimario, 0.6)
      y += 5
      texto("SALDOS", margin, y, 8, true, colorPrimario)
      y += 5

      const xUSD = 145
      const xARS = colDerecha

      texto("USD", xUSD, y, 7, true, gris, "right")
      texto("ARS", xARS, y, 7, true, gris, "right")
      y += 3
      lineaH(y, grisClarito, 0.2)
      y += 5

      function filaSaldo(label: string, usd: number | null, ars: number | null, resaltar = false) {
        if (resaltar) {
          doc.setFillColor(255, 243, 199)
          doc.rect(margin, y - 3.5, W - margin * 2, 7, "F")
        }
        texto(label, margin, y, 8.5, resaltar, resaltar ? [100, 70, 0] : [40,40,40])
        doc.setFont("helvetica", resaltar ? "bold" : "normal")
        doc.setFontSize(8.5)
        doc.setTextColor(...(resaltar ? [180, 100, 0] as [number,number,number] : [40,40,40] as [number,number,number]))
        doc.text(importeInformado(usd), xUSD, y, { align: "right" })
        doc.text(importeInformado(ars), xARS, y, { align: "right" })
        y += 7
      }

      filaSaldo("Saldo s/Gestión (compañía)", c.saldo_final_compania_usd, c.saldo_final_compania_ars)
      filaSaldo("Saldo s/Contraparte", c.saldo_final_contraparte_usd, c.saldo_final_contraparte_ars)
      lineaH(y - 2, grisClarito, 0.2)
      const difArs = control.totalArs
      const difUsd = control.totalUsd
      filaSaldo("Diferencia final", difUsd, difArs, true)
      filaSaldo("Residual por explicar", control.usd, control.ars, true)
      if (!control.completo) {
        texto("Evidencia de saldos o movimientos incompleta.", margin, y, 8, true, naranja)
        y += 5
      }
      if (control.legados) {
        texto("Posterioridad histórica: códigos originales conservados, sin reclasificación.", margin, y, 7, true, naranja)
        y += 5
      }
      texto("Resumen: detalle limitado a 20 comprobantes por categoría.", margin, y, 7, false, gris)
      y += 5

      y += 4
      lineaH(y, colorPrimario, 0.6)
      y += 7

      if (pendientes.length > 0) {
        texto("COMPOSICIÓN DE LA DIFERENCIA", margin, y, 8, true, colorPrimario)
        y += 6

        const gruposPDF: Record<string, typeof pendientes> = {}
        for (const m of pendientes) {
          const k = claveCategoriaGuardada(m.origen,m.estado_conciliacion || "pendiente")
          if (!gruposPDF[k]) gruposPDF[k] = []
          gruposPDF[k].push(m)
        }

        const xOrigen = margin
        const xFecha = margin + 6
        const xTipo = margin + 24
        const xComp = margin + 72
        const xImporte = colDerecha

        for (const [status, items] of Object.entries(gruposPDF)) {
          if (items.length === 0) continue
          const totalArs = items.reduce((a, m) => a + Number(m.importe_ars || 0), 0)
          const totalUsd = items.reduce((a, m) => a + Number(m.importe_usd || 0), 0)

          if (y > 260) { doc.addPage(); y = 20 }

          doc.setFillColor(245, 244, 240)
          doc.rect(margin, y - 3, W - margin * 2, 11, "F")
          texto(etiquetaGuardada(status).toUpperCase(), margin + 2, y + 1, 7, true, gris)
          texto(
            `${items.length} comp. | USD ${totalUsd.toLocaleString("es-AR", { minimumFractionDigits: 2 })} | ARS ${totalArs.toLocaleString("es-AR", { minimumFractionDigits: 2 })}`,
            colDerecha, y + 5, 6.5, false, gris, "right"
          )
          y += 13

          doc.setFontSize(6)
          doc.setTextColor(...grisClarito)
          doc.text("O", xOrigen, y)
          doc.text("FECHA", xFecha, y)
          doc.text("TIPO", xTipo, y)
          doc.text("COMPROBANTE", xComp, y)
          doc.text("IMPORTE ARS", xImporte, y, { align: "right" })
          y += 3.5
          lineaH(y, grisClarito, 0.1)
          y += 3

          const limite = Math.min(items.length, 20)
          for (let i = 0; i < limite; i++) {
            const m = items[i]
            if (y > 270) { doc.addPage(); y = 20 }
            doc.setFontSize(7)
            doc.setFont("helvetica", "normal")
            doc.setTextColor(60,60,60)
            doc.text(m.origen === "compania" ? "C" : "X", xOrigen, y)
            doc.text((m.fecha ?? "—").substring(0, 10), xFecha, y)
            doc.text((m.tipo_original ?? "").substring(0, 18), xTipo, y)
            doc.text((m.comprobante_raw ?? "").substring(0, 20), xComp, y)
            doc.text(
              Number(m.importe_ars).toLocaleString("es-AR", { minimumFractionDigits: 2 }),
              xImporte, y, { align: "right" }
            )
            y += 4.5
          }
          if (items.length > 20) {
            doc.setFontSize(7)
            doc.setTextColor(...gris)
            doc.text(`+ ${items.length - 20} comprobantes más…`, margin + 4, y)
            y += 5
          }
          y += 3
        }
      }

      lineaH(288, grisClarito, 0.2)
      texto(`Generado por Concilia · ${new Date().toLocaleString("es-AR")}`, W / 2, 293, 6.5, false, gris, "center")

      const nombreArchivo = [
        "conciliacion",
        c.contrapartes?.nombre ?? "proveedor",
        sociedad ?? "",
        c.periodo_label ?? c.id.substring(0,8)
      ].filter(Boolean).join("_")
        .toLowerCase()
        .replace(/\s+/g, "_")
        .replace(/[^a-z0-9_.-]/g, "")
      doc.save(`${nombreArchivo}.pdf`)
    } catch(e) {
      alert("Error al generar PDF: " + e)
    } finally {
      setGenerandoPDF(false)
    }
  }

  const { close: puedeOperativoCerrar, approve: puedeSupervisorAprobar, reopen: puedeSupervisorReabrir } = transitionPermissions(usuarioActual, c)

  const ESTADO_CONFIG: Record<string, { label: string; color: string }> = {
    borrador: { label: "Borrador", color: "bg-ink-100 text-ink-500" },
    en_proceso: { label: "En proceso", color: "bg-info-light text-info" },
    finalizada: { label: "Finalizada", color: "bg-warn-light text-warn" },
    cerrado_operativo: { label: "Cerrado por operativo", color: "bg-warn-light text-warn" },
    aprobado: { label: "Aprobado", color: "bg-ok-light text-ok" },
    reabierto: { label: "Reabierto", color: "bg-danger-light text-danger" },
  }
  const estadoCfg = ESTADO_CONFIG[c.estado] ?? { label: c.estado, color: "bg-ink-100 text-ink-500" }

  return (
    <div className="px-3 sm:px-6 py-4 sm:py-6 space-y-6 max-w-5xl mx-auto min-w-0">
      {/* Header */}
      <div>
        <Link href="/conciliaciones" className="text-2xs uppercase tracking-[0.2em] text-ink-500 hover:text-accent inline-flex items-center gap-1">
          <ArrowLeft size={11} /> Historial
        </Link>
        <div className="flex flex-wrap items-baseline justify-between gap-3 mt-2">
          <h1 className="h-page">
            {c.contrapartes?.nombre}
            {c.periodo_label && <span className="text-ink-500 text-2xl ml-2">· {c.periodo_label}</span>}
          </h1>
          <div className="flex items-center gap-2">
            <span className={`inline-flex items-center gap-1.5 text-xs font-semibold px-3 py-1 rounded-full ${estadoCfg.color}`}>
              {c.estado === "aprobado" ? <CheckCircle2 size={12} /> : c.estado === "cerrado_operativo" ? <Lock size={12} /> : <AlertCircle size={12} />}
              {estadoCfg.label}
            </span>
            <div className={`badge ${ok ? "badge-ok" : "badge-warn"} text-xs`}>
              {ok ? <CheckCircle2 size={12} /> : <AlertCircle size={12} />}
              {ok ? "Control consistente" : "Control por revisar"}
            </div>
            <button
              onClick={generarPDF}
              disabled={generandoPDF || !lecturaCompleta}
              title={!lecturaCompleta ? "No se puede emitir el PDF con una lectura incompleta de movimientos" : undefined}
              className="btn btn-secondary flex items-center gap-1.5 text-xs disabled:opacity-40"
            >
              <Printer size={13} />
              {generandoPDF ? "Generando…" : "Descargar PDF"}
            </button>
          </div>
        </div>
      </div>

      <section className="card space-y-2" aria-label="Próxima acción">
        <div className="text-xs text-ink-500 uppercase">Próxima acción</div>
        <div className="font-semibold">{proxima}</div>
        <p className="text-xs text-ink-600">El control monetario es informativo. La autorización del servidor y la revisión independiente siguen siendo obligatorias.</p>
        {!control.completo && <p className="text-xs text-warn">Evidencia de saldos o movimientos incompleta: no se puede afirmar que la diferencia esté explicada.</p>}
        {control.legados > 0 && <p className="text-xs text-warn">{control.legados} movimiento(s) con posterioridad bajo el criterio anterior. Se preservan los códigos y montos originales; requieren revisión explícita, no se usan como votos de aprendizaje.</p>}
      </section>
      {/* ── NUEVO: Banner de diferencia con CTA ── */}
      {!ok && (
        <div className="card border-warn/30 bg-warn-light/40 flex items-start justify-between gap-4">
          <div className="flex items-start gap-3">
            <AlertCircle size={16} className="text-warn flex-shrink-0 mt-0.5" />
            <div>
              <div className="text-sm font-semibold text-warn">
                Control pendiente · ARS {importeInformado(dif)} / USD {importeInformado(control.usd)}
              </div>
              <div className="text-xs text-ink-600 mt-0.5">
                {pendientes.length > 0
                  ? `${pendientes.length} movimiento${pendientes.length !== 1 ? "s" : ""} con excepción. Revisá la composición de la diferencia para entender el origen.`
                  : "La diferencia entre saldos no está explicada por pendientes ni ajustes."}
              </div>
            </div>
          </div>
          {pendientes.length > 0 && (
            <a
              href="#composicion"
              className="btn btn-secondary text-xs flex-shrink-0 text-warn border-warn/30 hover:bg-warn-light"
            >
              Ver pendientes <ArrowRight size={12} />
            </a>
          )}
        </div>
      )}

      {/* Datos generales */}
      <div className="card">
        <div className="grid grid-cols-2 md:grid-cols-4 gap-4 text-xs">
          <Dato label="Conciliada el" valor={new Date(c.created_at).toLocaleDateString("es-AR")} icon={<Calendar size={11} />} />
          <Dato label="TC Cierre" valor={c.tc_cierre?.toLocaleString("es-AR", { maximumFractionDigits: 4 })} />
          <Dato label="Conciliado por" valor={c.firmado_por ?? "—"} icon={<User size={11} />} />
          <Dato label="Aprobado por" valor={nombreAprobacion} icon={<User size={11} />} />
        </div>
      </div>

      {/* Saldos */}
      <div className="card">
        <div className="text-2xs uppercase tracking-wider text-ink-500 mb-3">Saldos</div>
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-ink-200">
              <th className="text-left text-2xs uppercase text-ink-500 pb-2"></th>
              <th className="text-right text-2xs uppercase text-ink-500 pb-2 w-40">USD</th>
              <th className="text-right text-2xs uppercase text-ink-500 pb-2 w-44">PESOS</th>
            </tr>
          </thead>
          <tbody>
            <FilaSaldo label="Saldo s/Gestión (compañía)" usd={c.saldo_final_compania_usd} ars={c.saldo_final_compania_ars} />
            <FilaSaldo
              label="Diferencia"
              usd={control.totalUsd}
              ars={control.totalArs}
              dif
            />
            <FilaSaldo label="Saldo s/Contraparte" usd={c.saldo_final_contraparte_usd} ars={c.saldo_final_contraparte_ars} />
          </tbody>
        </table>
      </div>

      {/* Composición de la diferencia — id para anchor desde el banner */}
      <div className="card" id="composicion">
        <div className="text-2xs uppercase tracking-wider text-ink-500 mb-3">Composición de la diferencia</div>

        {Object.entries(grupos).map(([status, items]) => {
          if (items.length === 0) return null
          const totalArs = items.reduce((acc, m) => acc + Number(m.importe_ars || 0), 0)
          const totalUsd = items.reduce((acc, m) => acc + Number(m.importe_usd || 0), 0)
          return (
            <details key={status} className="border border-ink-200 rounded-md mb-2">
              <summary className="px-3 py-2 cursor-pointer hover:bg-ink-50 flex items-center justify-between text-sm">
                <div className="flex-1">
                  <div className="font-medium">{etiquetaGuardada(status)}</div>
                  <div className="text-2xs text-ink-500">{items.length} comprobantes</div>
                </div>
                <div className="text-right text-xs">
                  <div className="num">{totalUsd.toLocaleString("es-AR", { minimumFractionDigits: 2 })} USD</div>
                  <div className="num">{totalArs.toLocaleString("es-AR", { minimumFractionDigits: 2 })} ARS</div>
                </div>
              </summary>
              <div className="overflow-x-auto"><table className="w-full text-2xs border-t border-ink-200 min-w-[560px]">
                <thead className="bg-ink-50">
                  <tr>
                    <th className="text-left px-2 py-1">Origen</th>
                    <th className="text-left px-2 py-1">Fecha</th>
                    <th className="text-left px-2 py-1">Tipo</th>
                    <th className="text-left px-2 py-1">Comprobante</th>
                    <th className="text-right px-2 py-1">ARS</th>
                    <th className="text-right px-2 py-1">USD</th>
                    <th className="px-2 py-1"></th>
                  </tr>
                </thead>
                <tbody>
                  {items.slice(0, 100).map((m) => (
                    <tr key={m.id} className="border-t border-ink-100">
                      <td className="px-2 py-1">
                        <span className={`badge ${m.origen === "compania" ? "badge-ink" : "badge-ok"}`}>
                          {m.origen === "compania" ? "C" : "X"}
                        </span>
                      </td>
                      <td className="px-2 py-1">{m.fecha}</td>
                      <td className="px-2 py-1 truncate max-w-[160px]">{m.tipo_original}</td>
                      <td className="px-2 py-1 font-mono">
                        <div className="flex items-center gap-1.5">
                          {m.comprobante_raw}
                          {m.clave_calculada && clavesAnteriores[m.clave_calculada] && (
                            <span className="text-2xs bg-amber-100 text-amber-700 px-1.5 py-0.5 rounded font-sans font-semibold whitespace-nowrap" title={`Ya estaba pendiente en ${clavesAnteriores[m.clave_calculada]}`}>
                              ↩ {clavesAnteriores[m.clave_calculada]}
                            </span>
                          )}
                        </div>
                      </td>
                      <td className="px-2 py-1 num text-right">{Number(m.importe_ars).toLocaleString("es-AR", { minimumFractionDigits: 2 })}</td>
                      <td className="px-2 py-1 num text-right">{Number(m.importe_usd).toLocaleString("es-AR", { minimumFractionDigits: 2 })}</td>
                      <td className="px-2 py-1">
                        {reclamosActivos[m.id] ? (
                          <span className="text-2xs text-warn font-semibold">⚑ En reclamo</span>
                        ) : (
                          <button
                            onClick={() => setModalReclamo({ movId: m.id, comprobante: m.comprobante_raw, importe: Number(m.importe_ars) })}
                            className="text-2xs text-ink-400 hover:text-warn border border-ink-200 hover:border-warn/40 px-1.5 py-0.5 rounded transition-colors"
                          >
                            + Reclamar
                          </button>
                        )}
                      </td>
                    </tr>
                  ))}
                  {items.length > 100 && (
                    <tr><td colSpan={6} className="px-2 py-1 text-center text-ink-400">+ {items.length - 100} más</td></tr>
                  )}
                </tbody>
              </table></div>
            </details>
          )
        })}

        {(c.ajustes_manuales?.length ?? 0) > 0 && (
          <details className="border border-ink-200 rounded-md mb-2">
            <summary className="px-3 py-2 cursor-pointer hover:bg-ink-50 flex items-center justify-between text-sm">
              <div className="flex-1">
                <div className="font-medium">Ajustes a realizar por MSU</div>
                <div className="text-2xs text-ink-500">{c.ajustes_manuales.length} ajustes manuales</div>
              </div>
              <div className="text-right text-xs">
                <div className="num">{c.ajustes_manuales.reduce((acc, a) => acc + (a.importe_usd || 0), 0).toLocaleString("es-AR", { minimumFractionDigits: 2 })} USD</div>
                <div className="num">{c.ajustes_manuales.reduce((acc, a) => acc + (a.importe_ars || 0), 0).toLocaleString("es-AR", { minimumFractionDigits: 2 })} ARS</div>
              </div>
            </summary>
            <div className="overflow-x-auto"><table className="w-full text-2xs border-t border-ink-200 min-w-[560px]">
              <thead className="bg-ink-50">
                <tr>
                  <th className="text-left px-2 py-1">Fecha</th>
                  <th className="text-left px-2 py-1">Concepto</th>
                  <th className="text-left px-2 py-1">Comprobante</th>
                  <th className="text-right px-2 py-1">USD</th>
                  <th className="text-right px-2 py-1">ARS</th>
                </tr>
              </thead>
              <tbody>
                {c.ajustes_manuales.map((a) => (
                  <tr key={a.id} className="border-t border-ink-100">
                    <td className="px-2 py-1">{a.fecha}</td>
                    <td className="px-2 py-1">{a.concepto}</td>
                    <td className="px-2 py-1 font-mono">{a.comprobante ?? ""}</td>
                    <td className="px-2 py-1 num text-right">{importeInformado(a.importe_usd)}</td>
                    <td className="px-2 py-1 num text-right">{importeInformado(a.importe_ars)}</td>
                  </tr>
                ))}
              </tbody>
            </table></div>
          </details>
        )}

        {pendientes.length === 0 && (c.ajustes_manuales?.length ?? 0) === 0 && (
          <div className="text-sm text-ink-400 italic text-center py-4">Sin pendientes ni ajustes registrados</div>
        )}

        <div className={`mt-4 pt-3 border-t-2 border-ink-700 px-2 py-2 rounded ${ok ? "bg-accent-light" : "bg-amber-50"}`}>
          <div className="flex items-center justify-between text-sm font-medium">
            <span className="flex items-center gap-1">
              {ok ? <CheckCircle2 size={14} className="text-accent" /> : <AlertCircle size={14} className="text-amber-700" />}
              Control de diferencia
            </span>
            <span className={`num ${ok ? "text-accent" : "text-amber-700"}`}>
              ARS {importeInformado(dif)} / USD {importeInformado(control.usd)}
            </span>
          </div>
        </div>
      </div>

      {/* Matches agrupados (Nivel 4) */}
      {matchesAgrupados.length > 0 && (
        <div className="card space-y-3">
          <div className="flex items-center justify-between">
            <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold flex items-center gap-2">
              <FileSpreadsheet size={11} className="text-accent" />
              Matches agrupados aceptados ({matchesAgrupados.length})
            </div>
            <span className="text-2xs text-ink-400">Combinaciones N↔1 detectadas por el motor nivel 4</span>
          </div>
          <div className="space-y-3">
            {matchesAgrupados.map(ma => {
              const movsN = ma.movs_lado_n.map(id => movsDeAgrupados[id]).filter(Boolean)
              const movUno = movsDeAgrupados[ma.mov_lado_1]
              const fmtNum = (n: number) => n.toLocaleString("es-AR", { minimumFractionDigits: 2 })
              const origenN = movsN[0]?.origen ?? "compania"
              const origen1 = movUno?.origen ?? "contraparte"

              return (
                <div key={ma.id} className="border border-ink-200 rounded-md p-3 bg-ink-50/50">
                  <div className="flex items-center justify-between mb-3">
                    <div className="flex items-center gap-2">
                      <span className="text-2xs uppercase tracking-wider text-ink-500 font-semibold">
                        {ma.tipo === "N_a_1" ? `${movsN.length} de compañía → 1 de contraparte` : `1 de compañía → ${movsN.length} de contraparte`}
                      </span>
                      <span className="text-2xs font-bold px-1.5 py-0.5 rounded bg-ok-light text-ok">
                        {Number(ma.score_confianza).toFixed(0)}%
                      </span>
                    </div>
                    <span className="text-2xs text-ok font-semibold">✓ Aceptado</span>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                    <div className="border border-ink-200 rounded p-2 bg-white">
                      <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold mb-2">
                        {origenN === "compania" ? "COMPAÑÍA" : "CONTRAPARTE"} · {movsN.length} comprobantes
                      </div>
                      <div className="space-y-1">
                        {movsN.map((m, idx) => (
                          <div key={idx} className="flex items-center gap-2 text-2xs py-1 border-b border-ink-100 last:border-0">
                            <span className="text-ink-500 font-mono">{m.fecha ?? "—"}</span>
                            <span className="flex-1 truncate">{m.tipo_original}</span>
                            <span className="font-mono">{m.comprobante_raw}</span>
                            <span className="num text-right font-semibold">{fmtNum(Math.abs(Number(m.importe_ars)))}</span>
                          </div>
                        ))}
                        <div className="flex items-center justify-between text-xs pt-1 border-t border-ink-300 font-semibold">
                          <span>Total</span>
                          <span className="num">{fmtNum(Number(ma.total_lado_n_ars))}</span>
                        </div>
                      </div>
                    </div>

                    <div className="border border-accent/30 rounded p-2 bg-accent/5">
                      <div className="text-2xs uppercase tracking-wider text-accent font-semibold mb-2">
                        {origen1 === "compania" ? "COMPAÑÍA" : "CONTRAPARTE"} · 1 movimiento
                      </div>
                      {movUno && (
                        <div className="space-y-1">
                          <div className="flex items-center gap-2 text-2xs py-1">
                            <span className="text-ink-500 font-mono">{movUno.fecha ?? "—"}</span>
                            <span className="flex-1 truncate">{movUno.tipo_original}</span>
                            <span className="font-mono">{movUno.comprobante_raw}</span>
                          </div>
                          <div className="flex items-center justify-between text-xs pt-1 border-t border-accent/30 font-semibold">
                            <span>Importe</span>
                            <span className="num">{fmtNum(Number(ma.importe_lado_1_ars))}</span>
                          </div>
                        </div>
                      )}
                    </div>
                  </div>

                  <div className="mt-2 flex items-center justify-between text-2xs">
                    <span className="text-ink-500">Diferencia:</span>
                    <span className={`font-mono font-semibold ${Math.abs(Number(ma.diferencia_ars)) < 0.01 && Math.abs(Number(ma.diferencia_usd)) < 0.01 ? "text-ok" : "text-warn"}`}>
                      {Math.abs(Number(ma.diferencia_ars)) < 1 ? "✓ Match exacto" : `${fmtNum(Number(ma.diferencia_ars))} ARS / ${fmtNum(Number(ma.diferencia_usd))} USD`}
                    </span>
                  </div>
                </div>
              )
            })}
          </div>
        </div>
      )}

      {/* Acciones de cierre */}
      <div className="card space-y-4">
        <div className="flex items-center justify-between">
          <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold">Estado y firmas</div>
          <button
            onClick={() => setMostrarHistorial(v => !v)}
            className="text-2xs text-ink-500 hover:text-accent flex items-center gap-1"
          >
            <History size={12} /> Historial {mostrarHistorial ? "▲" : "▼"}
          </button>
        </div>

        <div className="grid grid-cols-2 md:grid-cols-3 gap-4 text-xs">
          <div>
            <div className="text-2xs text-ink-400 mb-1">Cerrado por operativo</div>
            {c.cerrado_por ? (
              <div>
                <div className="font-semibold text-ink-800">{nombreCierre}</div>
                <div className="text-2xs text-ink-400">{c.cerrado_fecha ? new Date(c.cerrado_fecha).toLocaleString("es-AR") : "—"}</div>
              </div>
            ) : <div className="text-ink-300 italic">Pendiente</div>}
          </div>
          <div>
            <div className="text-2xs text-ink-400 mb-1">Aprobado por supervisor</div>
            {c.aprobado_por ? (
              <div>
                <div className="font-semibold text-ok">{nombreAprobacion}</div>
                <div className="text-2xs text-ink-400">{c.aprobado_fecha ? new Date(c.aprobado_fecha).toLocaleString("es-AR") : "—"}</div>
              </div>
            ) : <div className="text-ink-300 italic">Pendiente</div>}
          </div>
          {c.estado === "aprobado" && c.observacion_aprobacion && (
            <div>
              <div className="text-2xs text-ink-400 mb-1">Obs. aprobación</div>
              <div className="text-ink-700">{c.observacion_aprobacion}</div>
            </div>
          )}
        </div>

        {firmas.length > 0 && (
          <div className="border-t border-ink-200 pt-3 space-y-2">
            <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold flex items-center gap-1.5">
              <Shield size={11} className="text-ok" /> Firmas registradas
            </div>
            {firmas.map((f, i) => {
              const label = f.tipo_firma === "cierre_operativo" ? "Cierre operativo" : "Aprobación supervisor"
              const color = f.tipo_firma === "cierre_operativo" ? "text-warn" : "text-ok"
              return (
                <div key={i} className="bg-ink-50 rounded-md p-2.5 text-xs space-y-1">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-2">
                      <Shield size={12} className={color} />
                      <span className="font-semibold">{label}</span>
                      <span className="text-2xs text-ink-500">{f === cierreVigente || f === aprobacionVigente ? "Ciclo vigente" : "Histórica"}</span>
                      <span className="text-ink-500">·</span>
                      <span>{f.usuario_nombre ?? "Usuario"}</span>
                    </div>
                    <span className="text-2xs text-ink-400">{new Date(f.firmado_en).toLocaleString("es-AR")}</span>
                  </div>
                  <div className="flex items-center gap-2 text-2xs">
                    <span className="text-ink-400">Hash:</span>
                    <span className="font-mono text-ink-600 break-all" title={f.hash_contenido}>
                      {f.hash_contenido.substring(0, 16)}…{f.hash_contenido.substring(f.hash_contenido.length - 16)}
                    </span>
                  </div>
                </div>
              )
            })}
          </div>
        )}

        <div className="flex flex-wrap items-center gap-3 pt-2 border-t border-ink-200">
          {puedeOperativoCerrar && (
            <button
              onClick={() => setMostrarModalCierre(true)}
              className="btn btn-primary flex items-center gap-2"
            >
              <Lock size={14} /> Cerrar conciliación
            </button>
          )}
          {puedeSupervisorAprobar && (
            <button
              onClick={() => setMostrarModalAprobacion(true)}
              className="btn btn-primary flex items-center gap-2"
              style={{ background: "#1A7A4A" }}
            >
              <CheckCircle2 size={14} /> Aprobar conciliación
            </button>
          )}
          {puedeSupervisorReabrir && (
            <button
              onClick={() => setMostrarModalReapertura(true)}
              className="btn btn-secondary flex items-center gap-2 text-danger"
            >
              <Unlock size={14} /> Reabrir
            </button>
          )}
          {!puedeOperativoCerrar && !puedeSupervisorAprobar && !puedeSupervisorReabrir && (
            <div className="text-2xs text-ink-400 italic">
              {c.estado === "aprobado" ? "✓ Conciliación aprobada y cerrada" : "No tenés permisos para modificar esta conciliación"}
            </div>
          )}
        </div>

        {mostrarHistorial && (
          <div className="border-t border-ink-200 pt-3 space-y-2">
            <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold mb-2">Log de cambios</div>
            {historial.length === 0 ? (
              <div className="text-2xs text-ink-400 italic">Sin registros</div>
            ) : (
              historial.map(h => (
                <div key={h.id} className="flex items-start gap-3 text-xs py-2 border-b border-ink-100 last:border-0">
                  <div className="w-1.5 h-1.5 rounded-full bg-accent mt-1.5 flex-shrink-0" />
                  <div className="flex-1">
                    <div className="flex items-center gap-2">
                      <span className="font-semibold">{(h.usuarios as any)?.nombre ?? "Sistema"}</span>
                      <span className="text-ink-400">→</span>
                      <span className={`text-2xs font-semibold px-1.5 py-0.5 rounded ${ESTADO_CONFIG[h.estado_nuevo]?.color ?? "bg-ink-100 text-ink-500"}`}>
                        {ESTADO_CONFIG[h.estado_nuevo]?.label ?? h.estado_nuevo}
                      </span>
                    </div>
                    {h.observacion && <div className="text-ink-500 mt-0.5">{h.observacion}</div>}
                    <div className="text-2xs text-ink-400 mt-0.5">{new Date(h.created_at).toLocaleString("es-AR")}</div>
                  </div>
                </div>
              ))
            )}
          </div>
        )}
      </div>

      {/* Modal cierre operativo */}
      {mostrarModalCierre && (
        <div className="fixed inset-0 bg-black/40 z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-xl p-6 max-w-md w-full shadow-xl space-y-4">
            <div className="text-base font-semibold flex items-center gap-2">
              <Shield size={16} className="text-accent" /> Cerrar conciliación con confirmación electrónica autenticada
            </div>
            <p className="text-sm text-ink-600">Una vez cerrada, ningún operativo podrá modificarla. Quedará registrado tu nombre, fecha y un hash criptográfico del contenido para verificar que no se altere.</p>
            <div>
              <label className="label">Observación (opcional)</label>
              <textarea value={observacion} onChange={e => setObservacion(e.target.value)} className="input w-full h-20 resize-none" placeholder="Notas para el supervisor…" />
            </div>
            <div>
              <label className="label flex items-center gap-1.5">
                <KeyRound size={11} /> Confirmá con tu contraseña *
              </label>
              <input
                type="password"
                value={password}
                onChange={e => { setPassword(e.target.value); setErrorPassword(null) }}
                className="input w-full"
                placeholder="Tu contraseña actual"
                autoFocus
              />
              {errorPassword && <div className="text-2xs text-danger mt-1">{errorPassword}</div>}
            </div>
            <div className="flex gap-2 justify-end">
              <button onClick={() => { setMostrarModalCierre(false); setPassword(""); setErrorPassword(null) }} className="btn btn-secondary">Cancelar</button>
              <button onClick={() => ejecutarAccion("cerrado_operativo")} disabled={accionando || !password} className="btn btn-primary disabled:opacity-40">
                <Lock size={13} /> {accionando ? "Firmando…" : "Firmar y cerrar"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Modal aprobación supervisor */}
      {mostrarModalAprobacion && (
        <div className="fixed inset-0 bg-black/40 z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-xl p-6 max-w-md w-full shadow-xl space-y-4">
            <div className="text-base font-semibold flex items-center gap-2">
              <Shield size={16} className="text-ok" /> Aprobar con confirmación electrónica autenticada
            </div>
            <p className="text-sm text-ink-600">Al aprobar, la conciliación queda firmada con tu nombre, fecha y un hash criptográfico que permite verificar la integridad del contenido aprobado.</p>
            <div>
              <label className="label">Observación (opcional)</label>
              <textarea value={observacion} onChange={e => setObservacion(e.target.value)} className="input w-full h-20 resize-none" placeholder="Comentarios de la revisión…" />
            </div>
            <div>
              <label className="label flex items-center gap-1.5">
                <KeyRound size={11} /> Confirmá con tu contraseña *
              </label>
              <input
                type="password"
                value={password}
                onChange={e => { setPassword(e.target.value); setErrorPassword(null) }}
                className="input w-full"
                placeholder="Tu contraseña actual"
                autoFocus
              />
              {errorPassword && <div className="text-2xs text-danger mt-1">{errorPassword}</div>}
            </div>
            <div className="flex gap-2 justify-end">
              <button onClick={() => { setMostrarModalAprobacion(false); setPassword(""); setErrorPassword(null) }} className="btn btn-secondary">Cancelar</button>
              <button onClick={() => ejecutarAccion("aprobado")} disabled={accionando || !password} className="btn btn-primary disabled:opacity-40" style={{ background: "#1A7A4A" }}>
                <CheckCircle2 size={13} /> {accionando ? "Firmando…" : "Firmar y aprobar"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Modal reapertura con causa raíz */}
      {mostrarModalReapertura && (
        <div className="fixed inset-0 bg-black/40 z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-xl p-6 max-w-md w-full shadow-xl space-y-4">
            <div className="text-base font-semibold">Reabrir conciliación</div>
            <p className="text-sm text-ink-600">La reapertura queda registrada en el historial. La edición posterior todavía no está habilitada en esta versión.</p>
            <div>
              <label className="label">Causa de reapertura *</label>
              <div className="grid grid-cols-2 gap-2 mt-1">
                {[
                  "Archivo incorrecto",
                  "Error de clasificación",
                  "Mapeo a corregir",
                  "Diferencia no explicada",
                  "Saldos incorrectos",
                  "Otro",
                ].map(causa => (
                  <button
                    key={causa}
                    type="button"
                    onClick={() => setCausaReapertura(causa)}
                    className={`text-xs px-3 py-2 rounded border text-left transition-colors ${
                      causaReapertura === causa
                        ? "border-danger bg-danger-light text-danger font-semibold"
                        : "border-ink-200 hover:border-ink-400 text-ink-700"
                    }`}
                  >
                    {causa}
                  </button>
                ))}
              </div>
            </div>
            <div>
              <label className="label">Detalle adicional (opcional)</label>
              <textarea
                value={observacion}
                onChange={e => setObservacion(e.target.value)}
                className="input w-full h-16 resize-none"
                placeholder="Descripción adicional para el operativo…"
              />
            </div>
            <div>
              <label className="label">Confirmá tu contraseña *</label>
              <input type="password" autoComplete="current-password" value={password}
                onChange={e => { setPassword(e.target.value); setErrorPassword(null) }} className="input w-full" />
              {errorPassword && <div className="text-2xs text-danger mt-1">{errorPassword}</div>}
            </div>
            <div className="flex gap-2 justify-end">
              <button onClick={() => { setMostrarModalReapertura(false); setCausaReapertura(""); setPassword(""); setErrorPassword(null) }} className="btn btn-secondary">Cancelar</button>
              <button onClick={() => ejecutarAccion("reabierto")} disabled={accionando || !causaReapertura || !password} className="btn btn-secondary text-danger disabled:opacity-40">
                <Unlock size={13} /> {accionando ? "Reabriendo…" : "Reabrir"}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Modal crear reclamo */}
      {modalReclamo && (
        <div className="fixed inset-0 bg-black/40 z-50 flex items-center justify-center p-4">
          <div className="bg-white rounded-xl p-6 max-w-md w-full shadow-xl space-y-4">
            <div className="text-base font-semibold flex items-center gap-2">
              <AlertCircle size={16} className="text-warn" /> Registrar reclamo
            </div>
            <p className="text-sm text-ink-600">
              Comprobante: <span className="font-mono font-semibold">{modalReclamo.comprobante}</span>
              {" · "}{Math.abs(modalReclamo.importe).toLocaleString("es-AR", { minimumFractionDigits: 2 })} ARS
            </p>
            <div>
              <label className="label">Descripción del reclamo *</label>
              <textarea
                value={reclamoDesc}
                onChange={e => setReclamoDesc(e.target.value)}
                className="input w-full h-20 resize-none"
                placeholder="Qué se está reclamando y a quién…"
                autoFocus
              />
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="label">Fecha límite</label>
                <input
                  type="date"
                  value={reclamoFecha}
                  onChange={e => setReclamoFecha(e.target.value)}
                  className="input w-full"
                  min={new Date().toISOString().slice(0, 10)}
                />
              </div>
              <div>
                <label className="label">Prioridad</label>
                <select
                  value={reclamoPrioridad}
                  onChange={e => setReclamoPrioridad(e.target.value)}
                  className="input w-full"
                >
                  <option value="baja">Baja</option>
                  <option value="normal">Normal</option>
                  <option value="alta">Alta</option>
                  <option value="critica">Crítica</option>
                </select>
              </div>
            </div>
            <div className="flex gap-2 justify-end">
              <button onClick={() => setModalReclamo(null)} className="btn btn-secondary">Cancelar</button>
              <button
                onClick={crearReclamo}
                disabled={guardandoReclamo || !reclamoDesc.trim()}
                className="btn btn-primary disabled:opacity-40"
              >
                {guardandoReclamo ? "Guardando…" : "Registrar reclamo"}
              </button>
            </div>
          </div>
        </div>
      )}

    </div>
  )
}

function Dato({ label, valor, icon }: { label: string; valor?: string | null; icon?: React.ReactNode }) {
  return (
    <div>
      <div className="text-2xs uppercase tracking-wider text-ink-500 mb-0.5 flex items-center gap-1">
        {icon}{label}
      </div>
      <div className="font-medium text-ink-800 text-sm">{valor || "—"}</div>
    </div>
  )
}

function FilaSaldo({ label, usd, ars, dif }: { label: string; usd: number | null; ars: number | null; dif?: boolean }) {
  const cls = dif ? "text-amber-700 font-medium" : "text-ink-900"
  return (
    <tr className="border-b border-ink-100">
      <td className={`py-2 ${cls}`}>{label}</td>
      <td className={`py-2 num text-right ${cls}`}>{importeInformado(usd)}</td>
      <td className={`py-2 num text-right ${cls}`}>{importeInformado(ars)}</td>
    </tr>
  )
}

function etiquetaGuardada(clave: string): string {
  const {causa,legada} = categoriaGuardada(clave)
  return (STATUS_LABELS[causa as StatusPendiente] ?? causa.replace(/_/g," ")) + (legada ? " (criterio anterior)" : "")
}

function agruparPorStatus(movs: MovGuardado[]): Record<string, MovGuardado[]> {
  const r: Record<string, MovGuardado[]> = {}
  for (const m of movs) {
    const k = claveCategoriaGuardada(m.origen,m.estado_conciliacion || "pendiente")
    if (!r[k]) r[k] = []
    r[k].push(m)
  }
  return r
}
