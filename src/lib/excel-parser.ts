import * as XLSX from "xlsx"
import type { MapeoCompania, MapeoContraparte, MovimientoNorm } from "@/types"

// ============================================================
// Utilidades de parseo
// ============================================================

export function parsearNumero(val: unknown): number {
  if (val === null || val === undefined || val === "") return 0
  if (typeof val === "number" && Number.isFinite(val)) return val
  if (typeof val !== "string") throw new Error("Importe inválido")
  const s = val.trim()
  if (!s) return 0
  // Argentine grouping is retained for a single separator followed by three digits.
  // Mixed separators must have valid grouping; ungrouped decimal text may use either.
  let canonical: string
  if (/^[+-]?\d{1,3}(?:\.\d{3})+(?:,\d+)?$/.test(s)) canonical=s.replace(/\./g,"").replace(",",".")
  else if (/^[+-]?\d{1,3}(?:,\d{3})+\.\d+$/.test(s)) canonical=s.replace(/,/g,"")
  else if (/^[+-]?\d+(?:[.,]\d+)?$/.test(s)) canonical=s.replace(",",".")
  else throw new Error("Importe inválido")
  const n=Number(canonical)
  if (!Number.isFinite(n)) throw new Error("Importe fuera de rango")
  return n
}

function importeFila(f: Record<string, unknown>, campo: string, idx: number, origen: string): number {
  try { return parsearNumero(f[campo]) }
  catch { throw new Error(origen + ": fila de datos " + (idx+1) + ", columna " + campo + ": importe inválido. Corregí el archivo antes de continuar.") }
}

function fechaValida(y: number,m: number,d: number): Date | null {
  const fecha=new Date(0)
  fecha.setFullYear(y,m-1,d)
  fecha.setHours(0,0,0,0)
  return fecha.getFullYear()===y && fecha.getMonth()===m-1 && fecha.getDate()===d ? fecha : null
}

export function parsearFecha(val: unknown): Date | null {
  if (val === null || val === undefined || val === "") return null
  if (typeof val === "number" && Number.isFinite(val)) {
    const d=XLSX.SSF.parse_date_code(val)
    return d ? fechaValida(d.y,d.m,d.d) : null
  }
  if (val instanceof Date) return Number.isFinite(val.getTime()) ? new Date(val.getTime()) : null
  if (typeof val !== "string") return null
  const s=val.trim()
  const local=s.match(/^(\d{1,2})[\/-](\d{1,2})[\/-](\d{2}|\d{4})$/)
  if(local) return fechaValida(Number(local[3])+(local[3].length===2?2000:0),Number(local[2]),Number(local[1]))
  const iso=s.match(/^(\d{4})-(\d{2})-(\d{2})$/)
  if(iso) return fechaValida(Number(iso[1]),Number(iso[2]),Number(iso[3]))
  return null
}

function parsearMoneda(val: unknown): "ARS" | "USD" | null {
  if (!val) return null
  const s = String(val).toUpperCase().trim()
  if (s.includes("USD") || s.includes("U$S") || s.includes("$U")) return "USD"
  if (s.includes("ARS") || s.includes("PES") || s.includes("$")) return "ARS"
  return null
}

// ============================================================
// Leer Excel → filas crudas
// ============================================================

export type ResultadoExcel = {
  columnas: string[]
  filas: Record<string, unknown>[]
}

export async function leerExcel(file: File): Promise<ResultadoExcel> {
  const buffer = await file.arrayBuffer()
  const wb = XLSX.read(buffer, { type: "array", cellDates: false })
  const ws = wb.Sheets[wb.SheetNames[0]]
  const raw = XLSX.utils.sheet_to_json<Record<string, unknown>>(ws, {
    defval: "",
    raw: true,
  })

  if (raw.length === 0) return { columnas: [], filas: [] }

  const columnas = Object.keys(raw[0])
  return { columnas, filas: raw }
}

// ============================================================
// Normalizar compañía
// ============================================================

export function normalizarCompania(
  filas: Record<string, unknown>[],
  mapeo: MapeoCompania,
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  _prefijo?: string
): MovimientoNorm[] {
  return filas
    .map((f, idx) => {
      const importeArs =
        importeFila(f,mapeo.importe_ars,idx,"Compañía") * (mapeo.importe_ars_invertir ? -1 : 1)
      const importeUsd =
        (mapeo.importe_usd ? importeFila(f,mapeo.importe_usd,idx,"Compañía") : 0) *
        (mapeo.importe_usd_invertir ? -1 : 1)

      const moneda = mapeo.moneda ? parsearMoneda(f[mapeo.moneda]) : null

      return {
        id_unico: `cmp_${idx}`,
        origen: "compania" as const,
        fecha: parsearFecha(f[mapeo.fecha]),
        tipo_original: mapeo.tipo ? String(f[mapeo.tipo] ?? "").trim() : "",
        tipo_normalizado: null,
        regla_id: null,
        comprobante_raw: mapeo.comprobante
          ? String(f[mapeo.comprobante] ?? "").trim()
          : "",
        clave_calculada: null,
        importe_ars: importeArs,
        importe_usd: importeUsd,
        moneda,
        descripcion: mapeo.descripcion
          ? String(f[mapeo.descripcion] ?? "").trim()
          : "",
        raw: f,
      }
    })
    .filter((m) => Object.values(m.raw).some(v => v !== null && v !== undefined && String(v).trim() !== ""))
}

// ============================================================
// Normalizar contraparte
// ============================================================

export function normalizarContraparte(
  filas: Record<string, unknown>[],
  mapeo: MapeoContraparte,
  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  _prefijo?: string
): MovimientoNorm[] {
  return filas
    .map((f, idx) => {
      // Lógica con importe_a_favor_cliente / importe_a_favor_contraparte
      let importe: number

      if (mapeo.importe_a_favor_cliente && mapeo.importe_a_favor_contraparte) {
        const favor = importeFila(f,mapeo.importe_a_favor_cliente,idx,"Contraparte")
        const contra = importeFila(f,mapeo.importe_a_favor_contraparte,idx,"Contraparte")
        importe = favor - contra
      } else {
        importe =
          importeFila(f,mapeo.importe,idx,"Contraparte") * (mapeo.importe_invertir ? -1 : 1)
      }

      const moneda = mapeo.moneda ? parsearMoneda(f[mapeo.moneda]) : null

      // Explicit USD mapping means the original amount is the ARS column.
      // Without it, a recognized USD row uses its single amount as USD, never ARS.
      if (mapeo.importe_usd && mapeo.importe_usd === mapeo.importe) throw new Error("Contraparte: las columnas ARS y USD deben ser distintas.")
      const importeUsd = mapeo.importe_usd ? importeFila(f,mapeo.importe_usd,idx,"Contraparte") * (mapeo.importe_usd_invertir ? -1 : 1) : moneda === "USD" ? importe : 0
      const importeArs = !mapeo.importe_usd && moneda === "USD" ? 0 : importe
      return {
        id_unico: `cont_${idx}`,
        origen: "contraparte" as const,
        fecha: parsearFecha(f[mapeo.fecha]),
        tipo_original: mapeo.tipo ? String(f[mapeo.tipo] ?? "").trim() : "",
        tipo_normalizado: null,
        regla_id: null,
        comprobante_raw: mapeo.comprobante
          ? String(f[mapeo.comprobante] ?? "").trim()
          : "",
        clave_calculada: null,
        importe_ars: importeArs,
        importe_usd: importeUsd,
        moneda,
        descripcion: mapeo.descripcion
          ? String(f[mapeo.descripcion] ?? "").trim()
          : "",
        raw: f,
      }
    })
    .filter((m) => Object.values(m.raw).some(v => v !== null && v !== undefined && String(v).trim() !== ""))
}

// ============================================================
// Exportar resultado a Excel
// ============================================================

export type OpcionesExportacion = {
  papel?: import("@/types").PapelConciliacion | null
  contraparte?: string
  periodoLabel?: string
  firmadoPor?: string
  aprobadoPor?: string
  sociedad?: string
  cuentaInterna?: string
  fechaCreacion?: string
  estado?: string
  matchesAgrupados?: {
    tipo: string
    total_lado_n_ars: number
    importe_lado_1_ars: number
    diferencia_ars: number
    score_confianza: number
    movs_lado_n_detalle: { fecha: string; tipo: string; comprobante: string; importe: number }[]
    mov_lado_1_detalle?: { fecha: string; tipo: string; comprobante: string; importe: number }
  }[]
}

export function exportarResultadoExcel(
  resultado: import("@/types").ResultadoConciliacion,
  opciones: OpcionesExportacion = {}
): ArrayBuffer {
  const wb = XLSX.utils.book_new()

  // Hoja resumen
  const resumen = resultado.resumen
  const papel = opciones.papel

  const resumenData: unknown[][] = [
    ["CONCILIACIÓN DE CUENTAS CORRIENTES"],
    [],
    ["Contraparte", opciones.contraparte ?? ""],
    ["Período", opciones.periodoLabel ?? ""],
    ["Sociedad", opciones.sociedad ?? ""],
    ["Cuenta interna", opciones.cuentaInterna ?? ""],
    ["Fecha", opciones.fechaCreacion ?? new Date().toISOString().slice(0, 10)],
    ["Estado", opciones.estado ?? ""],
    ["Conciliado por", opciones.firmadoPor ?? ""],
    ["Aprobado por", opciones.aprobadoPor ?? ""],
    [],
    ["RESUMEN"],
    ["Conciliados (exactos)", resumen.conciliados],
    ["Conciliados con dif. cambio", resumen.conciliados_dif_ars],
    ["Conciliados con dif. real", resumen.conciliados_dif_real],
    ["Pendientes compañía", resumen.pendientes_compania],
    ["Pendientes contraparte", resumen.pendientes_contraparte],
    ["Ajustes propios", resumen.ajustes_propios],
  ]

  if (papel) {
    resumenData.push(
      [],
      ["SALDOS"],
      ["", "USD", "ARS"],
      ["Saldo s/Compañía", papel.saldos.final_compania_usd, papel.saldos.final_compania_ars],
      ["Saldo s/Contraparte", papel.saldos.final_contraparte_usd, papel.saldos.final_contraparte_ars],
      ["Diferencia esperada", papel.diferencia_esperada_usd, papel.diferencia_esperada_ars],
      ["Diferencia explicada", papel.diferencia_explicada_usd, papel.diferencia_explicada_ars],
      ["Control (debe ser 0)", papel.diferencia_sin_explicar_usd, papel.diferencia_sin_explicar_ars],
    )
  }

  const wsResumen = XLSX.utils.aoa_to_sheet(resumenData)
  wsResumen["!cols"] = [{ wch: 30 }, { wch: 20 }, { wch: 20 }]
  XLSX.utils.book_append_sheet(wb, wsResumen, "Resumen")

  // Hoja movimientos por estado
  const movHeaders = ["Origen", "Fecha", "Tipo", "Comprobante", "Clave", "Importe ARS", "Importe USD", "Moneda", "Estado", "Match ID"]
  const movRows = resultado.movimientos.map(m => [
    m.origen,
    m.fecha?.toISOString().slice(0, 10) ?? "",
    m.tipo_original,
    m.comprobante_raw,
    m.clave_calculada ?? "",
    m.importe_ars,
    m.importe_usd,
    m.moneda ?? "",
    m.estado,
    m.match_id ?? "",
  ])

  const wsMovs = XLSX.utils.aoa_to_sheet([movHeaders, ...movRows])
  wsMovs["!cols"] = [{ wch: 12 }, { wch: 12 }, { wch: 30 }, { wch: 20 }, { wch: 20 }, { wch: 15 }, { wch: 15 }, { wch: 8 }, { wch: 22 }, { wch: 20 }]
  XLSX.utils.book_append_sheet(wb, wsMovs, "Movimientos")

  // Hoja pendientes compañía
  const pendCmp = resultado.movimientos.filter(m => m.estado === "pendiente" && m.origen === "compania")
  if (pendCmp.length > 0) {
    const ws = XLSX.utils.aoa_to_sheet([movHeaders, ...pendCmp.map(m => [
      m.origen, m.fecha?.toISOString().slice(0, 10) ?? "", m.tipo_original, m.comprobante_raw,
      m.clave_calculada ?? "", m.importe_ars, m.importe_usd, m.moneda ?? "", m.estado, m.match_id ?? "",
    ])])
    ws["!cols"] = wsMovs["!cols"]
    XLSX.utils.book_append_sheet(wb, ws, "Pend. Compañía")
  }

  // Hoja pendientes contraparte
  const pendCont = resultado.movimientos.filter(m => m.estado === "pendiente" && m.origen === "contraparte")
  if (pendCont.length > 0) {
    const ws = XLSX.utils.aoa_to_sheet([movHeaders, ...pendCont.map(m => [
      m.origen, m.fecha?.toISOString().slice(0, 10) ?? "", m.tipo_original, m.comprobante_raw,
      m.clave_calculada ?? "", m.importe_ars, m.importe_usd, m.moneda ?? "", m.estado, m.match_id ?? "",
    ])])
    ws["!cols"] = wsMovs["!cols"]
    XLSX.utils.book_append_sheet(wb, ws, "Pend. Contraparte")
  }

  // Hoja matches agrupados
  if (opciones.matchesAgrupados && opciones.matchesAgrupados.length > 0) {
    const agrupadosData: unknown[][] = [
      ["MATCHES AGRUPADOS ACEPTADOS"],
      [],
      ["Tipo", "Total N (ARS)", "Importe 1 (ARS)", "Diferencia ARS", "Confianza %"],
    ]
    for (const ma of opciones.matchesAgrupados) {
      agrupadosData.push([ma.tipo, ma.total_lado_n_ars, ma.importe_lado_1_ars, ma.diferencia_ars, ma.score_confianza])
      agrupadosData.push(["  Comprobantes lado N:"])
      for (const m of ma.movs_lado_n_detalle) {
        agrupadosData.push(["  ", m.fecha, m.tipo, m.comprobante, m.importe])
      }
      if (ma.mov_lado_1_detalle) {
        agrupadosData.push(["  Lado 1:", ma.mov_lado_1_detalle.fecha, ma.mov_lado_1_detalle.tipo, ma.mov_lado_1_detalle.comprobante, ma.mov_lado_1_detalle.importe])
      }
      agrupadosData.push([])
    }
    const wsAgrup = XLSX.utils.aoa_to_sheet(agrupadosData)
    wsAgrup["!cols"] = [{ wch: 20 }, { wch: 15 }, { wch: 15 }, { wch: 15 }, { wch: 12 }]
    XLSX.utils.book_append_sheet(wb, wsAgrup, "Matches Agrupados")
  }

  return XLSX.write(wb, { bookType: "xlsx", type: "array" }) as ArrayBuffer
}

// ============================================================
// Info del archivo fuente (hash + metadata)
// ============================================================

export async function obtenerInfoArchivo(
  file: File,
  filasProcessadas: number
): Promise<{ nombre_archivo: string; tamanio_bytes: number; hash_sha256: string; filas_raw: number }> {
  const buffer = await file.arrayBuffer()
  const hashBuffer = await crypto.subtle.digest("SHA-256", buffer)
  const hashArray = Array.from(new Uint8Array(hashBuffer))
  const hash = hashArray.map(b => b.toString(16).padStart(2, "0")).join("")

  return {
    nombre_archivo: file.name,
    tamanio_bytes: file.size,
    hash_sha256: hash,
    filas_raw: filasProcessadas,
  }
}
