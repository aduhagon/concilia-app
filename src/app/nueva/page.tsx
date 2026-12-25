"use client"

export const dynamic = "force-dynamic"

import { resumirPropuestas, intervaloActivo, compararEsfuerzo } from "@/lib/productividad"
import { useEffect, useLayoutEffect, useState, useMemo, useRef } from "react"
import { useRouter } from "next/navigation"
import { supabase } from "@/lib/supabase-client"
import { useUser } from "@/lib/user-context"
import { leerExcel, normalizarCompania, normalizarContraparte, exportarResultadoExcel, obtenerInfoArchivo } from "@/lib/excel-parser"
import { conciliar, aceptarAgrupacion, type ResultadoConciliacionConLog } from "@/lib/motor-conciliacion"
import { armarPapelConciliacion } from "@/lib/papel-conciliacion"
import { clasificacionNuevaValida } from "@/lib/clasificacion-pendientes"
import type {
  PlantillaProveedor, ResultadoConciliacion,
  SaldosBilaterales, AjusteManual, ClasificacionPendientes, PapelConciliacion,
} from "@/types"
import { Upload, Play, Download, AlertCircle, CheckCircle2, FileSpreadsheet, Trash2, Save, Loader2 } from "lucide-react"
import ProgresoEjecucion, { type EtapaProceso } from "@/components/ProgresoEjecucion"
import TablaConFiltros from "@/components/TablaConFiltros"
import { sameExecutionInputs, type ExecutionInputs } from "@/lib/d005-execution-inputs"
import { resumirExcepciones } from "@/lib/d004-excepciones"
import { validarArchivosImportacion } from "@/lib/d004-importacion"
import DecisionesMotorView from "@/components/DecisionesMotorView"
import EditorSaldos from "@/components/EditorSaldos"
import EditorAjustes from "@/components/EditorAjustes"
import ClasificadorPendientes from "@/components/ClasificadorPendientes"
import AprendizajePanel from "@/components/AprendizajePanel"
import PapelConciliacionView from "@/components/PapelConciliacionView"
import { useShortcuts } from "@/lib/use-shortcuts"
import { useToast } from "@/components/Toast"

type Contraparte = { id: string; nombre: string }
type CuentaProveedor = { id: string; sociedad_nombre: string; cuenta_interna: string; descripcion: string | null }

const SALDOS_VACIOS: SaldosBilaterales = {
  inicial_compania_ars: 0, inicial_compania_usd: 0,
  inicial_contraparte_ars: 0, inicial_contraparte_usd: 0,
  final_compania_ars: 0, final_compania_usd: 0,
  final_contraparte_ars: 0, final_contraparte_usd: 0,
  tc_cierre: 0,
}

// Financial drafts are transient: never recover unscoped legacy browser data.
const LEGACY_DRAFT_KEYS = ["nueva-cuenta-proveedor-id","nueva-contraparte-id","nueva-periodo","nueva-saldos","nueva-clasif","nueva-ajustes","nueva-firma","nueva-aprob"]
function useDraftState<T>(initial: T): [T, (v: T | ((prev: T) => T)) => void, () => void] {
  const [state, setState] = useState<T>(initial)
  return [state, setState, () => setState(initial)]
}

export default function NuevaConciliacionPage() {
  const { usuario, cargando } = useUser()
  useEffect(() => {
    try {
      for (const key of LEGACY_DRAFT_KEYS) localStorage.removeItem(key)
    } catch {
      // Storage may be unavailable. Never read or write draft values.
    }
  }, [])
  if (cargando || !usuario) return <div className="px-6 py-6">Sesión requerida para conciliar.</div>
  return <NuevaConciliacionSession key={JSON.stringify([usuario.id, usuario.grupo_id])} />
}

function NuevaConciliacionSession() {
  const { usuario } = useUser()
  const [contrapartes, setContrapartes] = useState<Contraparte[]>([])
  const [cuentasCargadas, setCuentasProveedor] = useState<CuentaProveedor[]>([])
  const [cuentasScope, setCuentasScope] = useState("")
  const [plantillaScope, setPlantillaScope] = useState("")
  const [cuentaProveedorId, setCuentaProveedorId, clearCuentaProveedorId] = useDraftState<string>("")
  const [contraparteId, setContraparteId, clearContraparteId] = useDraftState<string>("")
  const [periodoLabel, setPeriodoLabel, clearPeriodo] = useDraftState<string>("")
  const [saldos, setSaldos, clearSaldos] = useDraftState<SaldosBilaterales>(SALDOS_VACIOS)
  const [clasificacion, setClasificacion, clearClasif] = useDraftState<ClasificacionPendientes>({})
  const [ajustes, setAjustes, clearAjustes] = useDraftState<AjusteManual[]>([])
  const [firmadoPor, setFirmadoPor, clearFirma] = useDraftState<string>("")
  const [aprobadoPor, setAprobadoPor, clearAprob] = useDraftState<string>("")

  const grupoId = usuario?.grupo_id ?? null
  const selectionScope = JSON.stringify([grupoId, contraparteId])
  const cuentasProveedor = cuentasScope === selectionScope ? cuentasCargadas : []
  const cuentaVigente = cuentasProveedor.some(c => c.id === cuentaProveedorId)

  const [plantilla, setPlantilla] = useState<PlantillaProveedor | null>(null)
  const [archivoCmp, setArchivoCmp] = useState<File | null>(null)
  const [archivoCont, setArchivoCont] = useState<File | null>(null)
  const [indicadoresIniciales, setIndicadoresIniciales] = useState<{ total: number; exactos: number; revision: number } | null>(null)
  const [ejecucionAprendizaje,setEjecucionAprendizaje]=useState<string|null>(null)
  const latestLearningRun=useRef<string|null>(null)
  const [rechazadosAprendizaje,setRechazadosAprendizaje]=useState<Set<string>>(new Set())
  const [tiempoProcesoMs, setTiempoProcesoMs] = useState<number | null>(null)
  const [resultadoBruto, setResultado] = useState<ResultadoConciliacionConLog | null>(null)
  const [executionInputs, setExecutionInputs] = useState<ExecutionInputs | null>(null)
  const currentInputs = useMemo<ExecutionInputs | null>(() => archivoCmp && archivoCont && plantilla && grupoId && cuentaVigente && plantillaScope === selectionScope && plantilla.contraparte_id === contraparteId && periodoLabel ? {
    company:archivoCmp,counterparty:archivoCont,template:plantilla,account:cuentaProveedorId,party:contraparteId,period:periodoLabel,group:grupoId
  } : null, [archivoCmp, archivoCont, plantilla, grupoId, cuentaVigente, plantillaScope, selectionScope, contraparteId, periodoLabel, cuentaProveedorId])
  const latestInputs=useRef(currentInputs)
  useLayoutEffect(() => {
    latestInputs.current = currentInputs
  }, [currentInputs])
  const resultado=sameExecutionInputs(executionInputs,currentInputs)?resultadoBruto:null
  const executionCounts=useRef({company:0,counterparty:0})
  const runLock=useRef(false)
  const [etapa, setEtapa] = useState<EtapaProceso>("idle")
  const [filasCompania, setFilasCompania] = useState<number | undefined>(undefined)
  const [filasContraparte, setFilasContraparte] = useState<number | undefined>(undefined)
  const procesando = etapa !== "idle" && etapa !== "listo" && etapa !== "error"
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const [revisionActivaMs, setRevisionActivaMs] = useState(0)
  const [manualMin, setManualMin] = useState("")
  const [conciliaMin, setConciliaMin] = useState("")
  const [valorHora, setValorHora] = useState("")
  const [frecuenciaMensual, setFrecuenciaMensual] = useState("")
  const comparacionValida = manualMin.trim() !== "" && conciliaMin.trim() !== "" && Number.isFinite(Number(manualMin)) && Number.isFinite(Number(conciliaMin)) && Number(manualMin) > 0 && Number(conciliaMin) >= 0
  const horasLiberadas = comparacionValida ? compararEsfuerzo(manualMin, conciliaMin)?.horas ?? null : null
  const proyeccionValida = valorHora.trim() !== "" && frecuenciaMensual.trim() !== "" && Number.isFinite(Number(valorHora)) && Number.isFinite(Number(frecuenciaMensual)) && Number(valorHora) >= 0 && Number(frecuenciaMensual) >= 0 && Number.isInteger(Number(frecuenciaMensual))

  const revisionDisponible = Boolean(resultado) && !guardando
  useEffect(() => {
    if (!revisionDisponible) return
    let ultimaActividad: number | null = null
    let anterior = performance.now()
    const tick = () => {
      const ahora = performance.now()
      const desde = anterior
      anterior = ahora
      if (document.hidden || !document.hasFocus() || ultimaActividad === null) return
      const delta = intervaloActivo(desde, ahora, ultimaActividad, !document.hidden, document.hasFocus())
      if (delta > 0) setRevisionActivaMs(v => v + delta)
    }
    const actividad = () => {
      if (!document.hidden && document.hasFocus()) {
        tick()
        ultimaActividad = performance.now()
      }
    }
    const detener = () => { ultimaActividad = null; anterior = performance.now() }
    window.addEventListener("pointerdown", actividad)
    window.addEventListener("keydown", actividad)
    window.addEventListener("scroll", actividad, true)
    window.addEventListener("blur", detener)
    document.addEventListener("visibilitychange", detener)
    const timer = window.setInterval(tick, 1000)
    return () => {
      window.clearInterval(timer)
      window.removeEventListener("pointerdown", actividad)
      window.removeEventListener("keydown", actividad)
      window.removeEventListener("scroll", actividad, true)
      window.removeEventListener("blur", detener)
      document.removeEventListener("visibilitychange", detener)
    }
  }, [revisionDisponible, executionInputs])

  const saveLock = useRef(false)
  const saveRequestId = useRef<string | null>(null)
  const [conciliacionGuardadaId, setConciliacionGuardadaId] = useState<string | null>(null)

  const toast = useToast()
  const router = useRouter()

  const [tab, setTab] = useState<"papel" | "sugerencias" | "clasificacion" | "ajustes" | "movimientos" | "decisiones">("papel")
  const [sugerenciasRechazadas, setSugerenciasRechazadas] = useState<Set<string>>(new Set())
  const [sugerenciasAceptadas, setSugerenciasAceptadas] = useState<Set<string>>(new Set())
  const [tabMovs, setTabMovs] = useState<"conciliados" | "dif_cambio" | "dif_real" | "pend_cmp" | "pend_cont" | "ajustes_propios" | "no_clas">("pend_cmp")

  type UltimaConc = {
    periodo_label: string | null
    saldo_final_compania_ars: number | null
    saldo_final_compania_usd: number | null
    saldo_final_contraparte_ars: number | null
    saldo_final_contraparte_usd: number | null
    tc_cierre: number | null
  }
  const [ultimaConc, setUltimaConc] = useState<UltimaConc | null>(null)

  useEffect(() => {
    supabase.from("contrapartes").select("id, nombre").order("nombre").then(({ data }) => {
      setContrapartes((data ?? []) as Contraparte[])
    })
  }, [])

  useEffect(() => {
    let cancelled=false
    setPlantilla(null)
    setPlantillaScope("")
    setCuentasScope("")
    if (!grupoId || !contraparteId) {
      setPlantilla(null)
      setUltimaConc(null)
      setCuentasProveedor([])
      setCuentaProveedorId("")
      return
    }
    supabase
      .from("cuentas_proveedor")
      .select("id, cuenta_interna, descripcion, sociedad_id, sociedades(nombre)")
      .eq("contraparte_id", contraparteId)
      .eq("activo", true)
      .order("cuenta_interna")
      .then(({ data }) => {
        if(cancelled)return
        setCuentasProveedor((data ?? []).map((c: any) => ({
          id: c.id,
          sociedad_nombre: c.sociedades?.nombre ?? "—",
          cuenta_interna: c.cuenta_interna,
          descripcion: c.descripcion,
        })))
        setCuentasScope(selectionScope)
        if (data?.length === 1) setCuentaProveedorId(data[0].id)
        else setCuentaProveedorId("")
      })
    supabase.from("plantillas_proveedor").select("*").eq("contraparte_id", contraparteId).maybeSingle().then(({ data }) => {
      if(cancelled)return
      if (data) {
        setPlantillaScope(selectionScope)
        setPlantilla({
          id: data.id,
          contraparte_id: data.contraparte_id,
          mapeo_compania: data.mapeo_compania,
          mapeo_contraparte: data.mapeo_contraparte,
          reglas_tipos: data.reglas_tipos ?? [],
          tipos_sin_contraparte_compania: data.tipos_sin_contraparte_compania ?? [],
          tipos_sin_contraparte_externa: data.tipos_sin_contraparte_externa ?? [],
          config: data.config,
        })
      }
    })
    return ()=>{cancelled=true}
  }, [contraparteId, grupoId, selectionScope, setCuentaProveedorId])

  // Previous balances are reference data, never silently applied.
  const balanceScope = JSON.stringify([grupoId,contraparteId,cuentaProveedorId,periodoLabel])
  const [ultimaScope,setUltimaScope]=useState("")
  const ultimaVigente=ultimaScope===balanceScope?ultimaConc:null
  useEffect(() => {
    let cancelled=false
    setUltimaConc(null)
    setUltimaScope("")
    if (!grupoId || !contraparteId || !cuentaProveedorId || !periodoLabel) return
    supabase.rpc("obtener_ultima_conciliacion_vigente", {
      p_contraparte_id: contraparteId,
      p_cuenta_proveedor_id: cuentaProveedorId,
      p_periodo_referencia: periodoLabel,
    }).then(({data,error})=>{
      if(cancelled||error)return
      setUltimaConc(Array.isArray(data)&&data.length>0?data[0] as UltimaConc:null)
      setUltimaScope(balanceScope)
    })
    return ()=>{cancelled=true}
  }, [grupoId,contraparteId,cuentaProveedorId,periodoLabel,balanceScope])

  function copiarDeAnterior() {
    if (!ultimaVigente || saveLock.current || runLock.current) return
    const previo=ultimaVigente
    if(![previo.saldo_final_compania_ars,previo.saldo_final_compania_usd,previo.saldo_final_contraparte_ars,previo.saldo_final_contraparte_usd].every(v=>v!==null&&Number.isFinite(Number(v)))) {
      toast.show("Los saldos anteriores están incompletos. Ingresalos desde los comprobantes.","error")
      return
    }
    setSaldos(prev=>({
      ...prev,
      inicial_compania_ars: Number(previo.saldo_final_compania_ars),
      inicial_compania_usd: Number(previo.saldo_final_compania_usd),
      inicial_contraparte_ars: Number(previo.saldo_final_contraparte_ars),
      inicial_contraparte_usd: Number(previo.saldo_final_contraparte_usd),
    }))
  }

  const papel: PapelConciliacion | null = useMemo(() => {
    if (!resultado) return null
    return armarPapelConciliacion(resultado, saldos, ajustes, clasificacion)
  }, [resultado, saldos, ajustes, clasificacion])

  async function ejecutar() {
    if (!plantilla || !archivoCmp || !archivoCont || !currentInputs || runLock.current || saveLock.current || plantilla.contraparte_id!==contraparteId) return
    const inputs=currentInputs
    runLock.current=true
    const inicioProceso = performance.now()
    setTiempoProcesoMs(null)
    latestLearningRun.current=null
    setEjecucionAprendizaje(null)
    setRechazadosAprendizaje(new Set())
    setRevisionActivaMs(0)
    setManualMin("")
    setConciliaMin("")
    setValorHora("")
    setFrecuenciaMensual("")
    setIndicadoresIniciales(null)
    setExecutionInputs(null)
    setEtapa("leyendo_compania")
    setError(null)
    // A new execution must never retain the previous result or row-index classifications.
    setResultado(null)
    setClasificacion({})
    setSugerenciasAceptadas(new Set())
    setSugerenciasRechazadas(new Set())
    try {
      const cmpRaw = await leerExcel(archivoCmp)
      setFilasCompania(cmpRaw.filas.length)


      setEtapa("leyendo_contraparte")
      const contRaw = await leerExcel(archivoCont)
      setFilasContraparte(contRaw.filas.length)


      const problemas=validarArchivosImportacion(cmpRaw,contRaw,plantilla)
      if(problemas.length) throw new Error(problemas.join(" · "))
      setEtapa("normalizando")
      await new Promise(r => setTimeout(r, 0))
      const movsCmp = normalizarCompania(cmpRaw.filas, plantilla.mapeo_compania, "c")
      const movsCont = normalizarContraparte(contRaw.filas, plantilla.mapeo_contraparte, "x")

      setEtapa("conciliando")
      await new Promise(r => setTimeout(r, 0))
      const r = conciliar([...movsCmp, ...movsCont], plantilla)

      if(!sameExecutionInputs(inputs,latestInputs.current)) throw new Error("Los datos de origen cambiaron. Volvé a ejecutar la conciliación.")
      executionCounts.current={company:cmpRaw.filas.length,counterparty:contRaw.filas.length}
      setExecutionInputs(inputs)
      const learningRun=crypto.randomUUID()
      latestLearningRun.current=learningRun
      setEjecucionAprendizaje(learningRun)
      setEtapa("listo")
      setResultado(r)
      setIndicadoresIniciales(resumirPropuestas(r.movimientos))
      setTiempoProcesoMs(performance.now() - inicioProceso)
      setTab("papel")
    } catch (e) {
      setEtapa("error")
      setError(e instanceof Error ? e.message : "Error desconocido")
    } finally {runLock.current=false}
  }

  async function guardar() {
    if (!resultado || !papel || guardando || saveLock.current || runLock.current || !sameExecutionInputs(executionInputs,latestInputs.current)) return
    saveLock.current = true
    setGuardando(true)
    try {
      if (!archivoCmp || !archivoCont || !grupoId || !cuentaProveedorId || !contraparteId)
        throw new Error("Completá la cuenta, contraparte y ambos archivos de origen.")
      const meses = ["Enero","Febrero","Marzo","Abril","Mayo","Junio","Julio","Agosto","Septiembre","Octubre","Noviembre","Diciembre"]
      const partes = periodoLabel.trim().split(/\s+/)
      const mes = meses.findIndex(m => m.toLowerCase() === partes[0]?.toLowerCase()) + 1
      const anio = Number(partes[1])
      if (partes.length !== 2 || mes < 1 || !Number.isInteger(anio) || anio < 1900 || anio > 9999)
        throw new Error("Seleccioná un período válido.")
      const { data: periodo, error: periodoError } = await supabase.from("periodos")
        .select("id,estado").eq("grupo_id",grupoId).eq("anio",anio).eq("mes",mes).maybeSingle()
      if (periodoError || !periodo || periodo.estado !== "abierto")
        throw new Error("El período debe existir y estar abierto antes de guardar.")
      const periodoId = periodo.id
      const { data: { session }, error: sessionError } = await supabase.auth.getSession()
      if (sessionError || !session) throw new Error("Sesión vencida. Volvé a ingresar.")
      const [infoCmp, infoCont] = await Promise.all([
        obtenerInfoArchivo(archivoCmp, executionCounts.current.company),
        obtenerInfoArchivo(archivoCont, executionCounts.current.counterparty),
      ])
      const id = saveRequestId.current ?? (saveRequestId.current = crypto.randomUUID())
      const sourceIds = { compania: crypto.randomUUID(), contraparte: crypto.randomUUID() }
      const ids = new Map<string,string>()
      for (const m of resultado.movimientos) {
        if (ids.has(m.id_unico)) throw new Error("El resultado contiene identificadores de movimiento repetidos.")
        ids.set(m.id_unico, crypto.randomUUID())
      }
      if (resultado.movimientos.some(m=>m.estado==="pendiente" && clasificacion[m.id_unico] && !clasificacionNuevaValida(m.origen,clasificacion[m.id_unico])))
        throw new Error("Revisá las clasificaciones incompatibles antes de guardar.")
      const movimientos = resultado.movimientos.map(m => ({
        id: ids.get(m.id_unico),
        archivo_fuente_id: m.origen === "compania" ? sourceIds.compania : sourceIds.contraparte,
        origen: m.origen, fecha: m.fecha?.toISOString().slice(0,10),
        tipo_original: m.tipo_original, tipo_normalizado: m.tipo_normalizado,
        comprobante_raw: m.comprobante_raw, clave_calculada: m.clave_calculada,
        importe_ars: m.importe_ars, importe_usd: m.importe_usd, moneda: m.moneda, descripcion: m.descripcion,
        estado_conciliacion: m.estado === "pendiente" ? (clasificacion[m.id_unico] ?? "pendiente") : m.estado,
      }))
      const archivos = (["compania","contraparte"] as const).map(origen => {
        const info = origen === "compania" ? infoCmp : infoCont
        return { id: sourceIds[origen], origen, nombre_original: info.nombre_archivo,
          hash_sha256: info.hash_sha256, filas_detectadas: info.filas_raw,
          filas_procesadas: movimientos.filter(m => m.origen === origen).length }
      })
      const agrupaciones = (resultado.sugerencias_agrupadas ?? []).filter(s => sugerenciasAceptadas.has(s.id_unico)).map(s => {
        const n = s.movs_lado_n.map(k => ids.get(k))
        const uno = ids.get(s.mov_lado_1)
        if (!uno || !n.length || n.some(k => !k)) throw new Error("Agrupación con movimientos inexistentes.")
        return { tipo:s.tipo,movs_lado_n:n,mov_lado_1:uno,total_lado_n_ars:s.total_lado_n_ars,
          total_lado_n_usd:s.total_lado_n_usd,importe_lado_1_ars:s.importe_lado_1_ars,
          importe_lado_1_usd:s.importe_lado_1_usd,diferencia_ars:s.diferencia_ars,
          diferencia_usd:s.diferencia_usd,score_confianza:s.score_confianza }
      })
      const decisiones = (resultado.decisiones ?? []).map(d => {
        const mov_compania_id = ids.get(d.mov_compania_id_unico)
        const mov_contraparte_id = ids.get(d.mov_contraparte_id_unico)
        if (!mov_compania_id || !mov_contraparte_id) throw new Error("Una decisión del motor no corresponde a los movimientos que se guardarán")
        return {mov_compania_id,mov_contraparte_id,
        nivel_match:d.nivel_match,criterio:d.criterio,score_confianza:d.score_confianza,
        clave_compania:d.clave_compania ?? null,clave_contraparte:d.clave_contraparte ?? null,
        candidatos_evaluados:d.candidatos_evaluados,candidatos_descartados:d.candidatos_descartados ?? null,
        }
      })
      if(!sameExecutionInputs(executionInputs,latestInputs.current)) throw new Error("Los datos de origen cambiaron. Volvé a ejecutar la conciliación.")
      const response = await fetch("/api/conciliaciones/guardar", {
        method:"POST", redirect:"error", headers:{"Content-Type":"application/json",Authorization:`Bearer ${session.access_token}`},
        body:JSON.stringify({ id, header:{
          contraparte_id: contraparteId,
          cuenta_proveedor_id: cuentaProveedorId || null,
          periodo_label: periodoLabel,
          periodo_id: periodoId,
          saldo_inicial_compania_ars: saldos.inicial_compania_ars,
          saldo_inicial_compania_usd: saldos.inicial_compania_usd,
          saldo_inicial_contraparte_ars: saldos.inicial_contraparte_ars,
          saldo_inicial_contraparte_usd: saldos.inicial_contraparte_usd,
          saldo_final_compania_ars: saldos.final_compania_ars,
          saldo_final_compania_usd: saldos.final_compania_usd,
          saldo_final_contraparte_ars: saldos.final_contraparte_ars,
          saldo_final_contraparte_usd: saldos.final_contraparte_usd,
          tc_cierre: saldos.tc_cierre,
          diferencia_final_ars: papel.diferencia_sin_explicar_ars,
          ajustes_manuales: ajustes,
          clasificacion_pendientes: clasificacion,
          resumen: resultado.resumen,

        }, archivos,movimientos,agrupaciones,decisiones })
      })
      const payload = await response.json()
      if (!response.ok || payload?.ok !== true || payload.id !== id)
        throw new Error(payload?.error ?? "No se pudo confirmar el guardado.")
      setConciliacionGuardadaId(id)
      saveRequestId.current = null
      clearContraparteId()
      clearCuentaProveedorId()
      clearPeriodo()
      clearSaldos()
      clearClasif()
      clearAjustes()
      clearFirma()
      clearAprob()
      setArchivoCmp(null)
      setArchivoCont(null)
      setResultado(null)
    } catch (e) {
      toast.show(e instanceof Error ? e.message : "No se pudo confirmar el guardado.", "error")
    } finally {
      saveLock.current = false
      setGuardando(false)
    }
  }

  function descargar() {
    if (!resultado || !papel) return
    const cont = contrapartes.find((c) => c.id === contraparteId)
    const cuenta = cuentasProveedor.find(c => c.id === cuentaProveedorId)

    const movsPorIdUnico = new Map(resultado.movimientos.map(m => [m.id_unico, m]))
    const matchesAgrupadosExport = (resultado.sugerencias_agrupadas ?? [])
      .filter(s => sugerenciasAceptadas.has(s.id_unico))
      .map(s => {
        const movsN = s.movs_lado_n.map(id => movsPorIdUnico.get(id)).filter(Boolean) as typeof resultado.movimientos
        const movUno = movsPorIdUnico.get(s.mov_lado_1)
        return {
          tipo: s.tipo,
          total_lado_n_ars: s.total_lado_n_ars,
          importe_lado_1_ars: s.importe_lado_1_ars,
          diferencia_ars: s.diferencia_ars,
          score_confianza: s.score_confianza,
          movs_lado_n_detalle: movsN.map(m => ({
            fecha: m.fecha ? m.fecha.toISOString().slice(0, 10) : "",
            tipo: m.tipo_original,
            comprobante: m.comprobante_raw,
            importe: m.importe_ars,
          })),
          mov_lado_1_detalle: movUno ? {
            fecha: movUno.fecha ? movUno.fecha.toISOString().slice(0, 10) : "",
            tipo: movUno.tipo_original,
            comprobante: movUno.comprobante_raw,
            importe: movUno.importe_ars,
          } : undefined,
        }
      })

    const buf = exportarResultadoExcel(resultado, {
      papel,
      clasificacion,
      contraparte: cont?.nombre ?? "",
      periodoLabel,
      firmadoPor,
      aprobadoPor,
      sociedad: cuenta?.sociedad_nombre,
      cuentaInterna: cuenta?.cuenta_interna,
      fechaCreacion: new Date().toISOString().slice(0, 10),
      estado: "Borrador",
      matchesAgrupados: matchesAgrupadosExport.length > 0 ? matchesAgrupadosExport : undefined,
    })
    const blob = new Blob([buf], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" })
    const url = URL.createObjectURL(blob)
    const a = document.createElement("a")
    const nombreArchivo = [
      "conciliacion",
      cont?.nombre,
      cuenta?.sociedad_nombre,
      cuenta?.cuenta_interna,
      periodoLabel || new Date().toISOString().slice(0, 10),
    ].filter(Boolean).join("_")
      .toLowerCase()
      .replace(/\s+/g, "_")
      .replace(/[^a-z0-9_.-]/g, "")
    a.href = url
    a.download = `${nombreArchivo}.xlsx`
    a.click()
    URL.revokeObjectURL(url)
  }

  const reglasFaltantes = plantilla && plantilla.reglas_tipos.length === 0
  const mapeoIncompleto = plantilla && (
    !plantilla.mapeo_compania.fecha || !plantilla.mapeo_compania.tipo ||
    !plantilla.mapeo_compania.comprobante || !plantilla.mapeo_compania.importe_ars ||
    !plantilla.mapeo_contraparte.fecha || !plantilla.mapeo_contraparte.tipo ||
    !plantilla.mapeo_contraparte.comprobante || !plantilla.mapeo_contraparte.importe
  )

  const pendientes = resultado?.movimientos.filter((m) => m.estado === "pendiente") ?? []
  const sinClasif = pendientes.filter((m) => !clasificacionNuevaValida(m.origen,clasificacion[m.id_unico])).length
  const excepciones = resultado && papel ? resumirExcepciones(resultado,papel,clasificacion,sugerenciasAceptadas,sugerenciasRechazadas) : null
  const contraparteName = contrapartes.find((c) => c.id === contraparteId)?.nombre

  function limpiarBorrador() {
    clearContraparteId()
    clearCuentaProveedorId()
    clearPeriodo()
    clearSaldos()
    clearClasif()
    clearAjustes()
    clearFirma()
    clearAprob()
    setArchivoCmp(null)
    setArchivoCont(null)
    setResultado(null)
    toast.show("Borrador limpiado", "info")
  }

  useShortcuts(
    [
      {
        key: "s", ctrl: true, description: "Guardar conciliación",
        handler: () => {
          if (resultado && papel && !guardando) guardar()
        },
      },
    ],
    !!resultado
  )

  const hayBorrador = !!(periodoLabel || saldos.final_compania_ars !== 0 || saldos.tc_cierre !== 0 || ajustes.length > 0 || Object.keys(clasificacion).length > 0)

  const paso1Listo = !!(plantilla && plantilla.contraparte_id===contraparteId && !reglasFaltantes && !mapeoIncompleto && cuentaVigente && plantillaScope === selectionScope && grupoId)
  const paso2Listo = paso1Listo && !!(periodoLabel)
  const paso3Listo = paso2Listo && !!(archivoCmp && archivoCont)
  const pasoActivo = !paso1Listo ? 1 : !paso2Listo ? 2 : !paso3Listo ? 3 : resultado ? 4 : 3

  return (
    <div className="px-6 py-6 space-y-6">
      <div className="flex items-end justify-between border-b border-ink-200 pb-4">
        <div>
          <div className="text-2xs uppercase tracking-[0.2em] text-ink-500 mb-1">Conciliar</div>
          <h1 className="h-page">Nueva conciliación</h1>
          {hayBorrador && (
            <div className="text-2xs text-ok mt-1 flex items-center gap-1">
              <Save size={11} /> Borrador temporal: se pierde al salir o recargar
            </div>
          )}
        </div>
        {hayBorrador && (
          <button onClick={limpiarBorrador} className="btn btn-ghost text-danger">
            <Trash2 size={12} /> Limpiar borrador
          </button>
        )}
      </div>

      {/* Banner post-guardado con CTA al detalle */}
      {conciliacionGuardadaId && (
        <div className="card bg-ok-light/50 border-ok/30 flex items-center justify-between gap-4 py-4 px-5">
          <div className="flex items-center gap-3">
            <CheckCircle2 size={20} className="text-ok flex-shrink-0" />
            <div>
              <div className="text-sm font-semibold text-ok">Conciliación guardada correctamente</div>
              <div className="text-xs text-ink-600 mt-0.5">Podés ir al detalle para cerrarla y enviarla al supervisor.</div>
            </div>
          </div>
          <div className="flex items-center gap-2 flex-shrink-0">
            <button
              onClick={() => {
                setConciliacionGuardadaId(null)
              }}
              className="btn btn-ghost text-ink-400 text-xs"
            >
              Nueva conciliación
            </button>
            <button
              onClick={() => router.push(`/conciliaciones/${conciliacionGuardadaId}`)}
              className="btn btn-primary"
            >
              Ver detalle →
            </button>
          </div>
        </div>
      )}

      <StepperHorizontal pasoActivo={pasoActivo} paso1Listo={paso1Listo} paso2Listo={paso2Listo} paso3Listo={paso3Listo} hayResultado={!!resultado} />

      <section className="card">
        <PasoTitulo num="1" titulo="Proveedor y cuenta" completado={paso1Listo} />

        {/* Estado vacío: sin proveedores asignados */}
        {contrapartes.length === 0 ? (
          <div className="flex flex-col items-center gap-3 py-8 text-center">
            <div className="w-12 h-12 rounded-full bg-ink-100 flex items-center justify-center">
              <AlertCircle size={22} className="text-ink-400" />
            </div>
            <div>
              <div className="text-sm font-semibold text-ink-700">No tenés cuentas asignadas todavía</div>
              <div className="text-xs text-ink-500 mt-1 max-w-xs">
                Para empezar a conciliar, tu supervisor tiene que asignarte como conciliador de al menos una cuenta.
              </div>
            </div>
            <div className="text-xs text-ink-400 bg-ink-50 border border-ink-200 rounded-md px-4 py-3 max-w-xs">
              <strong className="text-ink-600">¿Qué hacer?</strong>
              <ol className="mt-1.5 space-y-1 text-left list-decimal list-inside">
                <li>Contactá a tu supervisor</li>
                <li>Pedile que te asigne en Plantillas → tu proveedor → campo Conciliador</li>
                <li>Volvé a esta pantalla una vez asignado</li>
              </ol>
            </div>
          </div>
        ) : (
          <>
            <select
              value={contraparteId}
              onChange={(e) => setContraparteId(e.target.value)}
              className="input"
            >
              <option value="">— elegir proveedor —</option>
              {contrapartes.map((c) => (
                <option key={c.id} value={c.id}>{c.nombre}</option>
              ))}
            </select>
            {contraparteId && cuentasProveedor.length > 0 && (
              <div className="mt-3">
                <label className="label">Sociedad / Cuenta corriente *</label>
                <select
                  value={cuentaProveedorId}
                  onChange={e => setCuentaProveedorId(e.target.value)}
                  className="input"
                >
                  <option value="">— elegir cuenta —</option>
                  {cuentasProveedor.map(c => (
                    <option key={c.id} value={c.id}>
                      {c.sociedad_nombre} · {c.cuenta_interna}{c.descripcion ? ` (${c.descripcion})` : ""}
                    </option>
                  ))}
                </select>
              </div>
            )}
            {contraparteId && cuentasProveedor.length === 0 && (
              <div className="mt-3 text-2xs text-warn flex items-center gap-1">
                <AlertCircle size={12} /> Este proveedor no tiene cuentas asignadas.
                <a href="/plantillas" className="underline ml-1">Ir a Plantillas →</a>
              </div>
            )}
          </>
        )}

        {plantilla && reglasFaltantes && (
          <Aviso variant="warn">La plantilla no tiene reglas configuradas. Andá a Plantillas para configurarla.</Aviso>
        )}
        {plantilla && !reglasFaltantes && mapeoIncompleto && (
          <Aviso variant="warn">Faltan campos obligatorios en el mapeo de columnas.</Aviso>
        )}
        {plantilla && !reglasFaltantes && !mapeoIncompleto && (
          <Aviso variant="ok">Plantilla lista — {plantilla.reglas_tipos.length} reglas configuradas.</Aviso>
        )}
      </section>

      {paso1Listo && (
        <section>
          <div className="flex items-center gap-2 mb-2 px-1">
            <PasoNum num="2" completado={paso2Listo} />
            <h2 className={`h-section ${paso2Listo ? "text-ink-900" : "text-ink-700"}`}>Período y saldos</h2>
          </div>

          {ultimaVigente && (
            <div className="card bg-ok-light/40 border-ok/30 space-y-2">
              <div className="flex items-start gap-2">
                <CheckCircle2 size={14} className="text-ok flex-shrink-0 mt-0.5" />
                <div className="text-xs text-ink-700 flex-1">
                  <strong>Saldos anteriores disponibles</strong>
                  {ultimaVigente.periodo_label && (
                    <> desde <strong>{ultimaVigente.periodo_label}</strong></>
                  )}.{" "}
                  Copialos únicamente si corresponden a esta cuenta y período. El tipo de cambio de cierre se ingresa por separado.
                </div>
              </div>
              {/* Detalle de saldos autocompletados */}
              <div className="grid grid-cols-2 md:grid-cols-4 gap-2 pl-5">
                {[
                  { label: "Cía ARS", value: ultimaVigente.saldo_final_compania_ars },
                  { label: "Cía USD", value: ultimaVigente.saldo_final_compania_usd },
                  { label: "Ctp ARS", value: ultimaVigente.saldo_final_contraparte_ars },
                  { label: "Ctp USD", value: ultimaVigente.saldo_final_contraparte_usd },
                ].map(({ label, value }) => (
                  <div key={label} className="text-2xs">
                    <span className="text-ink-500">{label}: </span>
                    <span className="font-mono font-semibold text-ink-700">
                      {value !== null
                        ? Number(value).toLocaleString("es-AR", { minimumFractionDigits: 2, maximumFractionDigits: 2 })
                        : "—"}
                    </span>
                  </div>
                ))}
              </div>
            </div>
          )}

          <EditorSaldos
            saldos={saldos}
            onChange={setSaldos}
            periodoLabel={periodoLabel}
            onPeriodoChange={setPeriodoLabel}
            onCopiarAnterior={ultimaVigente ? copiarDeAnterior : undefined}
            copiarAnteriorLabel={ultimaVigente?.periodo_label ? `Copiar saldos de ${ultimaVigente.periodo_label}` : "Copiar de mes anterior"}
          />
        </section>
      )}

      {paso1Listo && paso2Listo && (
        <section className="space-y-2">
          <div className="flex items-center gap-2 mb-2 px-1">
            <PasoNum num="3" completado={paso3Listo} />
            <h2 className={`h-section ${paso3Listo ? "text-ink-900" : "text-ink-700"}`}>Archivos del período</h2>
          </div>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <ArchivoCard label="Archivo COMPAÑÍA" file={archivoCmp} onFile={setArchivoCmp} />
            <ArchivoCard label="Archivo CONTRAPARTE" file={archivoCont} onFile={setArchivoCont} />
          </div>
        </section>
      )}

      {paso3Listo && (
        <div className="flex flex-col items-center gap-4 py-2">
          {etapa === "idle" || etapa === "listo" || etapa === "error" ? (
            <button
              onClick={ejecutar}
              disabled={!archivoCmp || !archivoCont}
              className="btn btn-primary btn-lg disabled:opacity-50 w-full sm:w-auto sm:min-w-[280px]"
            >
              <Play size={16} />
              {etapa === "listo" ? "Volver a ejecutar" : "Ejecutar conciliación"}
            </button>
          ) : null}
          <ProgresoEjecucion
            etapa={etapa}
            filasCompania={filasCompania}
            filasContraparte={filasContraparte}
          />
        </div>
      )}

      {resultadoBruto && !resultado && <Aviso variant="warn">Los archivos o datos de origen cambiaron. Volvé a ejecutar antes de revisar, exportar o guardar.</Aviso>}
      {error && (
        <div className="card border-red-200 bg-red-50">
          <div className="flex items-start gap-2 text-error">
            <AlertCircle size={16} />
            <div>
              <div className="font-medium text-sm">Error al procesar</div>
              <div className="text-xs mt-1">{error}</div>
            </div>
          </div>
        </div>
      )}

      {resultado && papel && (
        <section className="space-y-4">
          <section className="card space-y-3" aria-label="Productividad de conciliación">
            <h3 className="font-semibold text-sm">Productividad de conciliación</h3>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
          {indicadoresIniciales && <div className="border border-ink-200 rounded-md p-3 text-sm" data-testid="d007-proposals">Movimientos procesados: {indicadoresIniciales.total} · Propuestas sin diferencia: {indicadoresIniciales.exactos} · Otros estados para revisar: {indicadoresIniciales.revision}. Propuestas iniciales del motor, no validadas.</div>}
          <div className="border border-ink-200 rounded-md p-3 text-sm" data-testid="d007-human-decisions">
            <span className="font-medium">Decisiones de revisión actuales: </span>
            {sugerenciasAceptadas.size} agrupaciones aceptadas · {sugerenciasRechazadas.size} rechazadas · {pendientes.filter(m => clasificacionNuevaValida(m.origen,clasificacion[m.id_unico])).length} pendientes clasificados.
            <span className="block text-xs">Conteos actuales, no cantidad de clics ni tiempo de trabajo.</span>
          </div>
          <div className="border border-ink-200 rounded-md p-3 text-sm" data-testid="d007-review-time">Revisión activa estimada: {(revisionActivaMs / 60000).toFixed(1)} min. Ventana de actividad de 60 s; excluye pestaña oculta y pérdida de foco. No mide trabajo fuera de Concilia.</div>
          {tiempoProcesoMs !== null && <div className="border border-ink-200 rounded-md p-3 text-sm" data-testid="d007-processing-time"><span className="font-medium">Procesamiento técnico: </span>{(tiempoProcesoMs / 1000).toFixed(2)} s <span className="text-xs">(lectura, normalización y motor; no incluye revisión humana)</span></div>}
            </div>
          <details className="card text-sm">
            <summary className="font-medium cursor-pointer">Simular valor de productividad</summary>
            <p className="text-xs mt-2">Ingresá tiempos activos comparables del proceso completo. Los datos son locales y no se guardan.</p>
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 mt-3">
              <label>Tiempo manual (min)<input className="input w-full" type="number" min="0" step="any" value={manualMin} onChange={e=>setManualMin(e.target.value)} /></label>
              <label>Tiempo con Concilia (min)<input className="input w-full" type="number" min="0" step="any" value={conciliaMin} onChange={e=>setConciliaMin(e.target.value)} /></label>
              <label>Valor hora (USD)<input className="input w-full" type="number" min="0" step="any" value={valorHora} onChange={e=>setValorHora(e.target.value)} /></label>
              <label>Conciliaciones mensuales comparables<input className="input w-full" type="number" min="0" step="1" value={frecuenciaMensual} onChange={e=>setFrecuenciaMensual(e.target.value)} /></label>
            </div>
            {horasLiberadas !== null && <div className="mt-3 space-y-1">
              <p>Variación de capacidad por conciliación: {horasLiberadas.toFixed(2)} h</p>
              <p>Reducción de tiempo: {(horasLiberadas * 60 / Number(manualMin) * 100).toFixed(1)}%</p>
              {proyeccionValida && <p>Valor estimado de capacidad: USD {(horasLiberadas * Number(valorHora) * Number(frecuenciaMensual)).toFixed(2)}/mes · USD {(horasLiberadas * Number(valorHora) * Number(frecuenciaMensual) * 12).toFixed(2)}/año</p>}
            </div>}
            <p className="text-xs mt-2">Simulación, no ahorro financiero demostrado. Valores negativos indican mayor esfuerzo.</p>
          </details>
          </section>
          <div className="flex flex-col sm:flex-row sm:items-end justify-between gap-3 border-b border-ink-200 pb-3">
            <div className="flex items-center gap-2">
              <PasoNum num="4" />
              <h2 className="h-section">Papel de conciliación</h2>
              {sinClasif > 0 && (
                <span className="badge badge-warn ml-2">{sinClasif} pendientes sin clasificar</span>
              )}
            </div>
            <div className="flex gap-2">
              <button
                onClick={guardar}
                disabled={guardando}
                className="btn btn-secondary disabled:opacity-60"
              >
                {guardando
                  ? <><Loader2 size={14} className="animate-spin" /> Guardando…</>
                  : <><CheckCircle2 size={14} /> Guardar</>
                }
              </button>
              <button onClick={descargar} className="btn btn-primary">
                <Download size={14} /> Descargar Excel
              </button>
            </div>
          </div>

          {excepciones && (
            <div className="card space-y-3" aria-label="Centro de excepciones">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div><h3 className="font-semibold text-sm">Qué requiere tu atención</h3><p className="text-xs text-ink-500">Revisá las excepciones antes del cierre. Guardar no significa aprobar.</p></div>
                <span className={excepciones.controlOk ? "badge badge-ok" : "badge badge-warn"}>{excepciones.controlOk ? "Control de saldos consistente" : "Control de saldos por revisar"}</span>
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2">
                {[
                  {label:"Pendientes sin causa",hint:"Asignar una causa",n:excepciones.sinCausa,action:()=>setTab("clasificacion")},
                  {label:"Tipos sin regla",hint:"Revisar movimientos sin clasificar",n:excepciones.sinRegla,action:()=>{setTab("movimientos");setTabMovs("no_clas")}},
                  {label:"Agrupaciones por revisar",hint:"Evaluar coincidencias sugeridas",n:excepciones.agrupaciones,action:()=>setTab("sugerencias")},
                  {label:"Diferencias reales (filas)",hint:"Analizar diferencias de importe",n:excepciones.diferenciasReales,action:()=>{setTab("movimientos");setTabMovs("dif_real")}},
                  {label:"Diferencias de valoración (filas)",hint:"Revisar diferencias de cambio",n:excepciones.diferenciasValoracion,action:()=>{setTab("movimientos");setTabMovs("dif_cambio")}},
                  {label:"Ajustes inválidos",hint:"Revisar ajustes manuales",n:excepciones.ajustesInvalidos,action:()=>setTab("ajustes")},
                ].sort((a,b)=>Number(b.n>0)-Number(a.n>0)).map(item=><button type="button" key={item.label} onClick={item.action} disabled={item.n===0} className="text-left border border-ink-200 rounded-md p-3 hover:bg-ink-50 disabled:opacity-60">
                  <div className="text-lg font-semibold num">{item.n}</div><div className="text-xs font-medium text-ink-700">{item.label}</div><div className="mt-1 text-xs text-ink-500">{item.n>0 ? item.hint+" →" : "Sin incidencias detectadas"}</div>
                </button>)}
              </div>
              <div className="flex flex-wrap gap-4 text-xs">
                <span>Diferencia sin explicar ARS: <strong>{papel.diferencia_sin_explicar_ars.toLocaleString("es-AR",{minimumFractionDigits:2,maximumFractionDigits:2})}</strong></span>
                <span>USD: <strong>{papel.diferencia_sin_explicar_usd.toLocaleString("es-AR",{minimumFractionDigits:2,maximumFractionDigits:2})}</strong></span>
                <button type="button" className="underline" onClick={()=>setTab("papel")}>Ver papel de trabajo</button>
              </div>
            </div>
          )}
          <div className="flex gap-1 border-b border-ink-200 overflow-x-auto">
            <Tab active={tab === "papel"} onClick={() => setTab("papel")}>Presentación</Tab>
            {(resultado.sugerencias_agrupadas?.length ?? 0) > 0 && (
              <Tab active={tab === "sugerencias"} onClick={() => setTab("sugerencias")}>
                <span className="inline-flex items-center gap-1.5">
                  <span>Agrupados ({resultado.sugerencias_agrupadas.length})</span>
                  <span className="bg-warn-light text-warn text-2xs font-bold px-1.5 py-0.5 rounded">NUEVO</span>
                </span>
              </Tab>
            )}
            <Tab active={tab === "clasificacion"} onClick={() => setTab("clasificacion")}>
              Clasificar pendientes ({pendientes.length})
            </Tab>
            <Tab active={tab === "ajustes"} onClick={() => setTab("ajustes")}>
              Ajustes manuales ({ajustes.length})
            </Tab>
            <Tab active={tab === "movimientos"} onClick={() => setTab("movimientos")}>
              Movimientos detalle
            </Tab>
            <Tab active={tab === "decisiones"} onClick={() => setTab("decisiones")}>Decisiones ({resultado.decisiones.length})</Tab>
          </div>

          {tab === "papel" && (
            <div className="space-y-3">
              <div className="card-tight grid grid-cols-1 md:grid-cols-2 gap-3 text-xs">
                <div>
                  <label className="label">Conciliado por</label>
                  <input value={firmadoPor} onChange={(e) => setFirmadoPor(e.target.value)} placeholder="Nombre" className="input" />
                </div>
                <div>
                  <label className="label">Aprobado por</label>
                  <input value={aprobadoPor} onChange={(e) => setAprobadoPor(e.target.value)} placeholder="Nombre" className="input" />
                </div>
              </div>
              <PapelConciliacionView
                papel={papel}
                contraparte={contraparteName ?? "—"}
                periodoLabel={periodoLabel}
                fechaCierre={new Date().toISOString().slice(0, 10)}
                conciliadoPor={firmadoPor}
                conciliadoFecha={firmadoPor ? new Date().toISOString().slice(0, 10) : ""}
                aprobadoPor={aprobadoPor}
              />
            </div>
          )}

          {tab === "sugerencias" && resultado.sugerencias_agrupadas && (
            <SugerenciasAgrupadasView
              sugerencias={resultado.sugerencias_agrupadas}
              movimientos={resultado.movimientos}
              rechazadas={sugerenciasRechazadas}
              aceptadas={sugerenciasAceptadas}
              onAceptar={(id) => {
                if(saveLock.current || runLock.current || sugerenciasRechazadas.has(id)) return
                const nuevo=aceptarAgrupacion(resultado,id,sugerenciasAceptadas)
                if(!nuevo){toast.show("La agrupación ya no está disponible.","error");return}
                const sug=resultado.sugerencias_agrupadas.find(s=>s.id_unico===id)!
                const ids=new Set([...sug.movs_lado_n,sug.mov_lado_1])
                setClasificacion(prev=>Object.fromEntries(Object.entries(prev).filter(([key])=>!ids.has(key))))
                setSugerenciasAceptadas(prev=>new Set([...prev,id]))
                setResultado(nuevo)
                toast.show(`Match agrupado aceptado (${sug.movs_lado_n.length} ↔ 1)`, "ok")
              }}
              onRechazar={(id) => {
                if(!saveLock.current && !runLock.current && !sugerenciasAceptadas.has(id)) setSugerenciasRechazadas(prev=>new Set([...prev,id]))
              }}
            />
          )}

          {tab === "clasificacion" && (
            <>
              {ejecucionAprendizaje&&<AprendizajePanel key={ejecucionAprendizaje}
                ejecucion={ejecucionAprendizaje} rechazados={rechazadosAprendizaje}
                onReject={id=>{
                  if(saveLock.current||runLock.current||latestLearningRun.current!==ejecucionAprendizaje||!sameExecutionInputs(executionInputs,latestInputs.current))return false
                  setRechazadosAprendizaje(prev=>new Set([...prev,id]));return true
                }}
                cuenta={cuentaProveedorId} contraparte={contraparteId} periodo={periodoLabel}
                pendientes={pendientes} clasificacion={clasificacion} disabled={guardando||procesando}
                onAccept={(id,causa)=>{
                  if(saveLock.current||runLock.current||latestLearningRun.current!==ejecucionAprendizaje||!sameExecutionInputs(executionInputs,latestInputs.current)||clasificacion[id]||!resultado.movimientos.some(m=>m.id_unico===id&&m.estado==="pendiente"&&clasificacionNuevaValida(m.origen,causa)))return false
                  setClasificacion(prev=>prev[id]?prev:({...prev,[id]:causa}))
                  return true
                }} />}
              <ClasificadorPendientes pendientes={pendientes} clasificacion={clasificacion} onChange={setClasificacion} />
            </>
          )}

          {tab === "ajustes" && (
            <EditorAjustes ajustes={ajustes} onChange={setAjustes} />
          )}

          {tab === "decisiones" && <DecisionesMotorView resultado={resultado} />}

          {tab === "movimientos" && (
            <div className="space-y-3">
              <div className="flex gap-1 border-b border-ink-200 overflow-x-auto">
                <Tab active={tabMovs === "pend_cmp"} onClick={() => setTabMovs("pend_cmp")}>Pend. compañía ({resultado.resumen.pendientes_compania})</Tab>
                <Tab active={tabMovs === "pend_cont"} onClick={() => setTabMovs("pend_cont")}>Pend. contraparte ({resultado.resumen.pendientes_contraparte})</Tab>
                <Tab active={tabMovs === "conciliados"} onClick={() => setTabMovs("conciliados")}>Conciliados ({resultado.movimientos.filter(m=>m.estado==="conciliado").length} mov.)</Tab>
                <Tab active={tabMovs === "dif_cambio"} onClick={() => setTabMovs("dif_cambio")}>Dif. cambio ({resultado.resumen.conciliados_dif_ars})</Tab>
                <Tab active={tabMovs === "dif_real"} onClick={() => setTabMovs("dif_real")}>Dif. real ({resultado.resumen.conciliados_dif_real})</Tab>
                <Tab active={tabMovs === "ajustes_propios"} onClick={() => setTabMovs("ajustes_propios")}>Ajustes propios</Tab>
                <Tab active={tabMovs === "no_clas"} onClick={() => setTabMovs("no_clas")}>Sin clasificar</Tab>
              </div>
              {tabMovs === "pend_cmp" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "pendiente" && m.origen === "compania")} />}
              {tabMovs === "pend_cont" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "pendiente" && m.origen === "contraparte")} />}
              {tabMovs === "conciliados" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "conciliado")} />}
              {tabMovs === "dif_cambio" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "conciliado_dif_ars")} />}
              {tabMovs === "dif_real" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "conciliado_dif_real")} />}
              {tabMovs === "ajustes_propios" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "ajuste_propio")} />}
              {tabMovs === "no_clas" && <TablaConFiltros movs={resultado.movimientos.filter((m) => m.estado === "tipo_no_clasificado")} />}
            </div>
          )}
        </section>
      )}
    </div>
  )
}


function StepperHorizontal({ pasoActivo, paso1Listo, paso2Listo, paso3Listo, hayResultado }: {
  pasoActivo: number
  paso1Listo: boolean
  paso2Listo: boolean
  paso3Listo: boolean
  hayResultado: boolean
}) {
  const pasos = [
    { num: 1, label: "Proveedor", listo: paso1Listo },
    { num: 2, label: "Período", listo: paso2Listo },
    { num: 3, label: "Archivos", listo: paso3Listo },
    { num: 4, label: "Resultado", listo: hayResultado },
  ]
  return (
    <div className="flex items-center gap-0 mb-2">
      {pasos.map((p, i) => (
        <div key={p.num} className="flex items-center flex-1 last:flex-none">
          <div className="flex flex-col items-center gap-1">
            <div className={`w-7 h-7 rounded-full flex items-center justify-center text-xs font-medium transition-colors ${
              p.listo        ? "bg-ok text-white" :
              pasoActivo === p.num ? "bg-accent text-white" :
              "bg-ink-100 text-ink-400"
            }`}>
              {p.listo ? <CheckCircle2 size={14} /> : p.num}
            </div>
            <span className={`text-2xs whitespace-nowrap ${
              p.listo ? "text-ok" :
              pasoActivo === p.num ? "text-accent font-medium" :
              "text-ink-400"
            }`}>{p.label}</span>
          </div>
          {i < pasos.length - 1 && (
            <div className={`h-0.5 flex-1 mx-2 mb-4 rounded transition-colors ${p.listo ? "bg-ok" : "bg-ink-200"}`} />
          )}
        </div>
      ))}
    </div>
  )
}

function PasoTitulo({ num, titulo, completado = false }: { num: string; titulo: string; completado?: boolean }) {
  return (
    <div className="flex items-center gap-2 mb-3">
      <PasoNum num={num} completado={completado} />
      <span className={`text-xs font-medium ${completado ? "text-ok" : "text-ink-700"}`}>{titulo}</span>
      {completado && <CheckCircle2 size={13} className="text-ok" />}
    </div>
  )
}

function PasoNum({ num, completado = false }: { num: string; completado?: boolean }) {
  return (
    <span className={`inline-flex items-center justify-center w-6 h-6 rounded-full text-white text-2xs font-medium ${completado ? "bg-ok" : "bg-accent"}`}>
      {num}
    </span>
  )
}

function Aviso({ variant, children }: { variant: "ok" | "warn"; children: React.ReactNode }) {
  const cls = variant === "ok"
    ? "bg-accent-light border-accent/20 text-accent-dark"
    : "bg-amber-50 border-amber-200 text-amber-900"
  const Icon = variant === "ok" ? CheckCircle2 : AlertCircle
  return (
    <div className={`mt-3 px-3 py-2 border rounded text-xs flex items-start gap-2 ${cls}`}>
      <Icon size={14} className="mt-0.5" />
      <div>{children}</div>
    </div>
  )
}

type ArchivoPreview = {
  filas: number
  columnas: string[]
  alertas: string[]
  muestras: Record<string, string>[] // primeras 3 filas
}

function ArchivoCard({ label, file, onFile }: { label: string; file: File | null; onFile: (f: File) => void }) {
  const [preview, setPreview] = useState<ArchivoPreview | null>(null)
  const [leyendo, setLeyendo] = useState(false)

  async function handleFile(f: File) {
    onFile(f)
    setLeyendo(true)
    setPreview(null)
    try {
      const XLSX = await import("xlsx")
      const buf = await f.arrayBuffer()
      const wb = XLSX.read(buf, { type: "array" })
      const ws = wb.Sheets[wb.SheetNames[0]]
      const filas = XLSX.utils.sheet_to_json<Record<string, unknown>>(ws, { defval: "" })

      if (filas.length === 0) {
        setPreview({ filas: 0, columnas: [], alertas: ["El archivo no tiene filas de datos"], muestras: [] })
        setLeyendo(false)
        return
      }

      const columnas = Object.keys(filas[0])
      const alertas: string[] = []

      // Detectar columnas con mayoría de valores vacíos
      for (const col of columnas) {
        const vacios = filas.filter(r => r[col] === "" || r[col] === null || r[col] === undefined).length
        if (vacios > filas.length * 0.8) {
          alertas.push(`Columna "${col}": ${vacios} de ${filas.length} filas vacías`)
        }
      }

      // Detectar posibles columnas de importe con texto (no numérico)
      const colsImporte = columnas.filter(c =>
        /importe|monto|total|amount|saldo|debe|haber/i.test(c)
      )
      for (const col of colsImporte) {
        const noNumericos = filas.filter(r => {
          const v = r[col]
          return v !== "" && isNaN(Number(String(v).replace(/[$.,\s]/g, "")))
        }).length
        if (noNumericos > 0) {
          alertas.push(`Columna "${col}": ${noNumericos} valores no numéricos`)
        }
      }

      // Detectar filas completamente vacías
      const filasVacias = filas.filter(r => Object.values(r).every(v => v === "" || v === null)).length
      if (filasVacias > 0) alertas.push(`${filasVacias} fila${filasVacias !== 1 ? "s" : ""} completamente vacía${filasVacias !== 1 ? "s" : ""}`)

      // Muestras: primeras 3 filas, limitando a 5 columnas
      const colsMuestra = columnas.slice(0, 5)
      const muestras = filas.slice(0, 3).map(r => {
        const m: Record<string, string> = {}
        for (const c of colsMuestra) m[c] = String(r[c] ?? "")
        return m
      })

      setPreview({ filas: filas.length, columnas, alertas, muestras })
    } catch {
      setPreview({ filas: 0, columnas: [], alertas: ["No se pudo leer el archivo — verificá que sea un Excel válido (.xlsx o .xls)"], muestras: [] })
    } finally {
      setLeyendo(false)
    }
  }

  return (
    <div className="card space-y-3">
      <div className="text-2xs uppercase tracking-wider text-ink-500">{label}</div>
      <label className="btn btn-secondary cursor-pointer w-fit">
        <Upload size={14} />
        {file ? file.name : "Subir Excel"}
        <input
          type="file"
          accept=".xlsx,.xls"
          className="hidden"
          onChange={(e) => e.target.files?.[0] && handleFile(e.target.files[0])}
        />
      </label>

      {leyendo && (
        <div className="text-2xs text-ink-400 flex items-center gap-1.5 animate-pulse">
          <FileSpreadsheet size={11} /> Analizando archivo…
        </div>
      )}

      {preview && !leyendo && (
        <div className="space-y-2">
          {/* Resumen */}
          <div className="flex items-center gap-3 text-2xs">
            <span className={`font-semibold ${preview.filas === 0 ? "text-danger" : "text-ok"}`}>
              {preview.filas === 0 ? "Sin datos" : `${preview.filas} filas`}
            </span>
            {preview.columnas.length > 0 && (
              <span className="text-ink-400">{preview.columnas.length} columnas detectadas</span>
            )}
            {file && (
              <span className="text-ink-400">{(file.size / 1024).toFixed(1)} KB</span>
            )}
          </div>

          {/* Columnas detectadas */}
          {preview.columnas.length > 0 && (
            <div className="flex flex-wrap gap-1">
              {preview.columnas.slice(0, 8).map(c => (
                <span key={c} className="text-2xs bg-ink-100 text-ink-600 px-1.5 py-0.5 rounded font-mono">
                  {c}
                </span>
              ))}
              {preview.columnas.length > 8 && (
                <span className="text-2xs text-ink-400">+{preview.columnas.length - 8} más</span>
              )}
            </div>
          )}

          {/* Alertas */}
          {preview.alertas.length > 0 && (
            <div className="space-y-1">
              {preview.alertas.map((a, i) => (
                <div key={i} className="flex items-start gap-1.5 text-2xs text-warn bg-warn-light/50 px-2 py-1 rounded">
                  <AlertCircle size={11} className="flex-shrink-0 mt-0.5" />
                  {a}
                </div>
              ))}
            </div>
          )}

          {/* Muestra de datos */}
          {preview.muestras.length > 0 && preview.columnas.length > 0 && (
            <details className="text-2xs">
              <summary className="cursor-pointer text-ink-400 hover:text-ink-600 select-none">
                Ver primeras filas
              </summary>
              <div className="mt-1.5 overflow-x-auto">
                <table className="w-full text-2xs border border-ink-200 rounded">
                  <thead className="bg-ink-50">
                    <tr>
                      {preview.columnas.slice(0, 5).map(c => (
                        <th key={c} className="px-2 py-1 text-left text-ink-500 font-medium border-b border-ink-200 truncate max-w-[100px]">
                          {c}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {preview.muestras.map((m, i) => (
                      <tr key={i} className="border-t border-ink-100">
                        {preview.columnas.slice(0, 5).map(c => (
                          <td key={c} className="px-2 py-1 text-ink-600 truncate max-w-[100px]" title={m[c]}>
                            {m[c] || <span className="text-ink-300 italic">vacío</span>}
                          </td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </details>
          )}
        </div>
      )}
    </div>
  )
}

function Tab({ active, onClick, children }: { active: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      onClick={onClick}
      className={`px-3 py-2 text-xs font-medium whitespace-nowrap transition-colors border-b-2 ${
        active
          ? "border-accent text-accent"
          : "border-transparent text-ink-500 hover:text-ink-900"
      }`}
    >
      {children}
    </button>
  )
}

function SugerenciasAgrupadasView({
  sugerencias,
  movimientos,
  rechazadas,
  aceptadas,
  onAceptar,
  onRechazar,
}: {
  sugerencias: import("@/lib/motor-conciliacion").SugerenciaAgrupada[]
  movimientos: import("@/types").MovimientoResultado[]
  rechazadas: Set<string>
  aceptadas: Set<string>
  onAceptar: (id: string) => void
  onRechazar: (id: string) => void
}) {
  const movsPorId = new Map(movimientos.map(m => [m.id_unico, m]))
  const pendientes = sugerencias.filter(s => !rechazadas.has(s.id_unico) && !aceptadas.has(s.id_unico))
  const yaAceptadas = sugerencias.filter(s => aceptadas.has(s.id_unico))

  if (sugerencias.length === 0) {
    return (
      <div className="card text-center py-8 text-sm text-ink-400 italic">
        No se detectaron matches agrupados sugeridos
      </div>
    )
  }

  return (
    <div className="space-y-4">
      <div className="card bg-warn-light/30 border-warn/30">
        <div className="flex items-start gap-2">
          <div className="text-warn flex-shrink-0">⚠</div>
          <div className="text-xs text-ink-700">
            <strong>Sugerencias del motor — requieren tu validación.</strong>
            {" "}El motor detectó combinaciones donde la suma de varios movimientos coincide con uno solo del otro lado.
            Revisá cada caso y aceptá solo los que sean correctos. Aceptar marca los movimientos como conciliados.
          </div>
        </div>
      </div>

      {pendientes.length > 0 && (
        <div>
          <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold mb-2">
            Pendientes de revisar ({pendientes.length})
          </div>
          <div className="space-y-3">
            {pendientes.map(s => (
              <SugerenciaCard
                key={s.id_unico}
                sugerencia={s}
                movsPorId={movsPorId}
                onAceptar={() => onAceptar(s.id_unico)}
                onRechazar={() => onRechazar(s.id_unico)}
              />
            ))}
          </div>
        </div>
      )}

      {yaAceptadas.length > 0 && (
        <div>
          <div className="text-2xs uppercase tracking-wider text-ok font-semibold mb-2">
            ✓ Aceptadas ({yaAceptadas.length})
          </div>
          <div className="space-y-3">
            {yaAceptadas.map(s => (
              <SugerenciaCard
                key={s.id_unico}
                sugerencia={s}
                movsPorId={movsPorId}
                aceptada
              />
            ))}
          </div>
        </div>
      )}

      {rechazadas.size > 0 && (
        <div className="text-2xs text-ink-400 italic">
          {rechazadas.size} sugerencia(s) rechazada(s) — los movimientos siguen pendientes
        </div>
      )}
    </div>
  )
}

function SugerenciaCard({
  sugerencia: s,
  movsPorId,
  onAceptar,
  onRechazar,
  aceptada = false,
}: {
  sugerencia: import("@/lib/motor-conciliacion").SugerenciaAgrupada
  movsPorId: Map<string, import("@/types").MovimientoResultado>
  onAceptar?: () => void
  onRechazar?: () => void
  aceptada?: boolean
}) {
  const movsN = s.movs_lado_n.map(id => movsPorId.get(id)).filter(Boolean) as import("@/types").MovimientoResultado[]
  const movUno = movsPorId.get(s.mov_lado_1)
  const fmtNum = (n: number) => n.toLocaleString("es-AR", { minimumFractionDigits: 2 })

  const scoreColor = s.score_confianza >= 70 ? "text-ok bg-ok-light" :
                     s.score_confianza >= 60 ? "text-warn bg-warn-light" :
                     "text-danger bg-danger-light"

  return (
    <div className={`card border ${aceptada ? "border-ok/30 bg-ok-light/10" : "border-ink-200"}`}>
      <div className="flex items-center justify-between mb-3">
        <div className="flex items-center gap-2">
          <span className="text-2xs uppercase tracking-wider text-ink-500 font-semibold">
            {s.tipo === "N_a_1" ? `${movsN.length} de compañía → 1 de contraparte` : `1 de compañía → ${movsN.length} de contraparte`}
          </span>
          <span className={`text-2xs font-bold px-1.5 py-0.5 rounded ${scoreColor}`}>
            {s.score_confianza.toFixed(0)}% confianza
          </span>
        </div>
        {!aceptada && (
          <div className="flex gap-2">
            <button onClick={onRechazar} className="btn btn-secondary text-2xs py-1 px-2">
              Rechazar
            </button>
            <button onClick={onAceptar} className="btn btn-primary text-2xs py-1 px-2">
              ✓ Aceptar match
            </button>
          </div>
        )}
        {aceptada && (
          <span className="text-2xs text-ok font-semibold">✓ Aceptado</span>
        )}
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
        <div className="border border-ink-200 rounded-md p-2 bg-ink-50">
          <div className="text-2xs uppercase tracking-wider text-ink-500 font-semibold mb-2">
            {s.origen_n === "compania" ? "COMPAÑÍA" : "CONTRAPARTE"} · {movsN.length} comprobantes
          </div>
          <div className="space-y-1">
            {movsN.map(m => (
              <div key={m.id_unico} className="flex items-center gap-2 text-2xs py-1 border-b border-ink-100 last:border-0">
                <span className="text-ink-500 font-mono">{m.fecha ? new Date(m.fecha).toLocaleDateString("es-AR") : "—"}</span>
                <span className="flex-1 truncate">{m.tipo_original}</span>
                <span className="font-mono">{m.comprobante_raw}</span>
                <span className="num text-right font-semibold">{fmtNum(Math.abs(m.importe_ars))}</span>
              </div>
            ))}
            <div className="flex items-center justify-between text-xs pt-1 border-t border-ink-300 font-semibold">
              <span>Total</span>
              <span className="num">{fmtNum(s.total_lado_n_ars)}</span>
            </div>
          </div>
        </div>

        <div className="border border-accent/30 rounded-md p-2 bg-accent/5">
          <div className="text-2xs uppercase tracking-wider text-accent font-semibold mb-2">
            {s.origen_1 === "compania" ? "COMPAÑÍA" : "CONTRAPARTE"} · 1 movimiento
          </div>
          {movUno && (
            <div className="space-y-1">
              <div className="flex items-center gap-2 text-2xs py-1">
                <span className="text-ink-500 font-mono">{movUno.fecha ? new Date(movUno.fecha).toLocaleDateString("es-AR") : "—"}</span>
                <span className="flex-1 truncate">{movUno.tipo_original}</span>
                <span className="font-mono">{movUno.comprobante_raw}</span>
              </div>
              <div className="flex items-center justify-between text-xs pt-1 border-t border-accent/30 font-semibold">
                <span>Importe</span>
                <span className="num">{fmtNum(s.importe_lado_1_ars)}</span>
              </div>
            </div>
          )}
        </div>
      </div>

      <div className="mt-3 flex items-center justify-between text-2xs">
        <span className="text-ink-500">Diferencia:</span>
        <span className={`font-mono font-semibold ${Math.abs(s.diferencia_ars) < 1 ? "text-ok" : "text-warn"}`}>
          {Math.abs(s.diferencia_ars) < 1 ? "✓ Match exacto" : `${fmtNum(s.diferencia_ars)} ARS`}
        </span>
      </div>
    </div>
  )
}
