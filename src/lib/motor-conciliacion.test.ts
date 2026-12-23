import { describe, it, expect } from "vitest"
import { conciliar, aceptarAgrupacion } from "@/lib/motor-conciliacion"
import type { MovimientoNorm, PlantillaProveedor, ConstructorClave } from "@/types"

// ─── Helpers de fixtures ──────────────────────────────────────────────────────

function mov(overrides: Partial<MovimientoNorm> & {
  id_unico: string
  origen: "compania" | "contraparte"
  tipo_original: string
  importe_ars: number
}): MovimientoNorm {
  return {
    fecha: new Date("2024-05-15"),
    tipo_normalizado: null,
    regla_id: null,
    clave_calculada: null,
    comprobante_raw: "",
    importe_usd: 0,
    moneda: "ARS",
    descripcion: "",
    raw: {},
    ...overrides,
  }
}

// Constructor de clave en el formato REAL que espera el motor:
// { tipo: "visual", operaciones: [...] }. La operacion "campo" lee de m.raw,
// asi que el fixture pone el valor del comprobante en raw.comprobante.
const CLAVE_COMPROBANTE: ConstructorClave = {
  tipo: "visual",
  operaciones: [{ op: "campo", valor: "comprobante" }],
}

// Helper para crear un movimiento con clave: setea raw.comprobante para que
// construirClave lo lea, y tambien comprobante_raw para trazabilidad.
function movClave(overrides: Partial<MovimientoNorm> & {
  id_unico: string
  origen: "compania" | "contraparte"
  tipo_original: string
  importe_ars: number
  comprobante: string
}): MovimientoNorm {
  const { comprobante, ...resto } = overrides
  return mov({
    ...resto,
    comprobante_raw: comprobante,
    raw: { comprobante },
  })
}

function plantilla(overrides: Partial<PlantillaProveedor> = {}): PlantillaProveedor {
  return {
    id: "plantilla-test",
    contraparte_id: "contra-test",
    mapeo_compania: {} as any,
    mapeo_contraparte: {} as any,
    tipos_sin_contraparte_compania: [],
    tipos_sin_contraparte_externa: [],
    config: {
      tolerancia_importe: 1,
      ventana_dias_default: 5,
      moneda_separada: false,
    },
    reglas_tipos: [
      {
        id: "factura",
        label: "Facturas",
        tipo_compania: ["FAC", "FACTURA"],
        tipo_contraparte: ["FC", "FAC"],
        metodo_match: "clave",
        clave_compania: CLAVE_COMPROBANTE,
        clave_contraparte: CLAVE_COMPROBANTE,
        ventana_dias: 5,
        prioridad: 1,
      },
      {
        id: "pago",
        label: "Pagos",
        tipo_compania: ["PAGO", "TRANSF"],
        tipo_contraparte: ["PAGO", "TRANSF"],
        metodo_match: "importe_fecha",
        ventana_dias: 3,
        prioridad: 2,
      },
    ],
    ...overrides,
  }
}

// ─── Suite 1: Match por clave (Nivel 1) ───────────────────────────────────────

describe("Motor — match por clave (nivel 1)", () => {
  it("concilia dos movimientos con la misma clave e importe exacto", () => {
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, comprobante: "0001-00001234" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000, comprobante: "0001-00001234" }),
    ]
    const r = conciliar(movs, plantilla())
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    const x1 = r.movimientos.find(m => m.id_unico === "x1")!

    expect(c1.estado).toBe("conciliado")
    expect(x1.estado).toBe("conciliado")
    expect(c1.match_id).toBe("x1")
    expect(x1.match_id).toBe("c1")
  })

  it("construye la clave correctamente (no queda vacia)", () => {
    // Test de regresion: asegura que el fixture usa el formato ConstructorClave
    // correcto. Si la clave queda vacia, este test falla.
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, comprobante: "ABC-123" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000, comprobante: "ABC-123" }),
    ]
    const r = conciliar(movs, plantilla())
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    expect(c1.clave_calculada).toBe("ABC-123")
    expect(c1.estado).toBe("conciliado")
  })

  it("no concilia movimientos con clave diferente", () => {
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, comprobante: "0001-00001234" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000, comprobante: "0001-00009999" }),
    ]
    const r = conciliar(movs, plantilla())
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("pendiente")
    expect(r.movimientos.find(m => m.id_unico === "x1")!.estado).toBe("pendiente")
  })

  it("concilia con diferencia de importe dentro de tolerancia → conciliado", () => {
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000,    comprobante: "0001-0001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000.50, comprobante: "0001-0001" }),
    ]
    const r = conciliar(movs, plantilla())
    // Diferencia de $0.50 < tolerancia $1 → conciliado (dentro de tolerancia)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    expect(c1.estado).toBe("conciliado")
    expect(c1.match_id).toBe("x1")
  })

  it("misma clave con importe fuera de tolerancia → matchea como conciliado_dif_real", () => {
    const p = plantilla()
    p.config.tolerancia_importe = 0.01
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, comprobante: "0001-0001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150010, comprobante: "0001-0001" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    // La clave coincide → matchea igual, pero con estado de diferencia real
    expect(c1.estado).toBe("conciliado_dif_real")
    expect(c1.match_id).toBe("x1")
    expect(c1.diferencia_ars).toBeCloseTo(-10, 2)
  })

  it("no hace match arbitrario — duplicados indistinguibles quedan pendientes", () => {
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, comprobante: "0001-0001" }),
      movClave({ id_unico: "c2", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, comprobante: "0001-0001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 100000, comprobante: "0001-0001" }),
    ]
    const r = conciliar(movs, plantilla())
    const conciliados = r.movimientos.filter(m => m.estado === "conciliado")
    const pendientes  = r.movimientos.filter(m => m.estado === "pendiente")
    // D003: no se selecciona un duplicado por orden de entrada.
    expect(conciliados.length).toBe(0)
    expect(pendientes.length).toBe(3)
  })

  it("clave vacia no matchea (movimiento sin comprobante en raw)", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, raw: {} }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000, raw: {} }),
    ]
    const r = conciliar(movs, plantilla())
    // Sin comprobante en raw, la clave es "" y no debe matchear
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("pendiente")
    expect(r.movimientos.find(m => m.id_unico === "x1")!.estado).toBe("pendiente")
  })
})

// ─── Suite 2: Diferencia de cambio (USD) ──────────────────────────────────────

describe("Motor — match con dolares y diferencia de cambio", () => {
  it("misma clave, USD coincide y ARS coincide → conciliado", () => {
    const p = plantilla()
    p.config.moneda_separada = true
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, importe_usd: 100, moneda: "USD", comprobante: "U-1" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 100000, importe_usd: 100, moneda: "USD", comprobante: "U-1" }),
    ]
    const r = conciliar(movs, p)
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("conciliado")
  })

  it("misma clave, USD coincide pero ARS difiere → conciliado_dif_ars (diferencia de cambio)", () => {
    const p = plantilla()
    p.config.moneda_separada = true
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, importe_usd: 100, moneda: "USD", comprobante: "U-2" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 105000, importe_usd: 100, moneda: "USD", comprobante: "U-2" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    // USD igual (100=100), ARS difiere por tipo de cambio → conciliado_dif_ars
    expect(c1.estado).toBe("conciliado_dif_ars")
    expect(c1.match_id).toBe("x1")
  })

  it("misma clave pero USD difiere → conciliado_dif_real", () => {
    const p = plantilla()
    p.config.moneda_separada = true
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, importe_usd: 100, moneda: "USD", comprobante: "U-3" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 100000, importe_usd: 120, moneda: "USD", comprobante: "U-3" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    expect(c1.estado).toBe("conciliado_dif_real")
  })
})

// ─── Suite 3: Tolerancia por regla (override) ─────────────────────────────────

describe("Motor — tolerancia por regla", () => {
  it("el override de la regla pisa la tolerancia global", () => {
    const p = plantilla()
    p.config.tolerancia_importe = 0.01            // global muy estricta
    p.reglas_tipos[0].tolerancia_importe_override = 100  // regla factura mas laxa
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000, comprobante: "0001-0001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150050, comprobante: "0001-0001" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    // Diferencia $50 < override $100 → conciliado (no dif_real)
    expect(c1.estado).toBe("conciliado")
  })

  it("con override en 0 exige match exacto", () => {
    const p = plantilla()
    p.reglas_tipos[0].tolerancia_importe_override = 0
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 150000,    comprobante: "0001-0001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 150000.50, comprobante: "0001-0001" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    // Diferencia $0.50 > override 0 → conciliado_dif_real
    expect(c1.estado).toBe("conciliado_dif_real")
  })
})

// ─── Suite 4: Match por importe + fecha (Nivel 3) ────────────────────────────

describe("Motor — match por importe y fecha (nivel 3)", () => {
  it("concilia pagos con mismo importe dentro de la ventana de días", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "PAGO", importe_ars: 50000, fecha: new Date("2024-05-10") }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "PAGO", importe_ars: 50000, fecha: new Date("2024-05-12") }),
    ]
    const r = conciliar(movs, plantilla())
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("conciliado")
    expect(r.movimientos.find(m => m.id_unico === "x1")!.estado).toBe("conciliado")
  })

  it("no concilia pagos fuera de la ventana de días", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "PAGO", importe_ars: 50000, fecha: new Date("2024-05-01") }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "PAGO", importe_ars: 50000, fecha: new Date("2024-05-10") }),
    ]
    const r = conciliar(movs, plantilla())
    // Ventana es 3 días, diferencia es 9 días → no concilia
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("pendiente")
    expect(r.movimientos.find(m => m.id_unico === "x1")!.estado).toBe("pendiente")
  })

  it("elige el candidato más cercano en fecha cuando hay varios con el mismo importe", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1",    origen: "compania",    tipo_original: "PAGO", importe_ars: 75000, fecha: new Date("2024-05-15") }),
      mov({ id_unico: "x_cer", origen: "contraparte", tipo_original: "PAGO", importe_ars: 75000, fecha: new Date("2024-05-16") }), // 1 día
      mov({ id_unico: "x_lej", origen: "contraparte", tipo_original: "PAGO", importe_ars: 75000, fecha: new Date("2024-05-17") }), // 2 días
    ]
    const r = conciliar(movs, plantilla())
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    expect(c1.match_id).toBe("x_cer")
  })

  it("no matchea por importe+fecha si falta la fecha en un lado", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "PAGO", importe_ars: 50000, fecha: null }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "PAGO", importe_ars: 50000, fecha: new Date("2024-05-12") }),
    ]
    const r = conciliar(movs, plantilla())
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("pendiente")
  })
})

// ─── Suite 5: Prioridad de reglas ─────────────────────────────────────────────

describe("Motor — prioridad de reglas", () => {
  it("un tipo que matchea dos reglas cae en la de mayor prioridad (menor numero)", () => {
    // Armamos dos reglas que ambas matchean el tipo "FAC", con prioridades distintas.
    const p = plantilla({
      reglas_tipos: [
        {
          id: "regla_baja",
          label: "Baja prioridad",
          tipo_compania: ["FAC"],
          tipo_contraparte: ["FC"],
          metodo_match: "clave",
          clave_compania: CLAVE_COMPROBANTE,
          clave_contraparte: CLAVE_COMPROBANTE,
          prioridad: 50,
        },
        {
          id: "regla_alta",
          label: "Alta prioridad",
          tipo_compania: ["FAC"],
          tipo_contraparte: ["FC"],
          metodo_match: "clave",
          clave_compania: CLAVE_COMPROBANTE,
          clave_contraparte: CLAVE_COMPROBANTE,
          prioridad: 1,
        },
      ],
    })
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania", tipo_original: "FAC", importe_ars: 100000, comprobante: "F-1" }),
    ]
    const r = conciliar(movs, p)
    const c1 = r.movimientos.find(m => m.id_unico === "c1")!
    // Debe clasificarse en la regla de prioridad 1
    expect(c1.regla_id).toBe("regla_alta")
  })
})

// ─── Suite 6: Tipos sin contraparte (AJUSTE_PROPIO) ──────────────────────────

describe("Motor — tipos sin contraparte", () => {
  it("marca como ajuste_propio los tipos excluidos de compañía", () => {
    const p = plantilla()
    p.tipos_sin_contraparte_compania = ["NOTA_CREDITO_INTERNA"]
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania", tipo_original: "NOTA_CREDITO_INTERNA", importe_ars: 5000 }),
    ]
    const r = conciliar(movs, p)
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("ajuste_propio")
  })

  it("marca como ajuste_propio los tipos excluidos de contraparte", () => {
    const p = plantilla()
    p.tipos_sin_contraparte_externa = ["AJUSTE_INTERNO"]
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "AJUSTE_INTERNO", importe_ars: 3000 }),
    ]
    const r = conciliar(movs, p)
    expect(r.movimientos.find(m => m.id_unico === "x1")!.estado).toBe("ajuste_propio")
  })

  it("clasifica por startsWith (prefijo del tipo)", () => {
    const p = plantilla()
    p.tipos_sin_contraparte_compania = ["DIF.CAMBIO"]
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania", tipo_original: "DIF.CAMBIO DEBITO", importe_ars: 200 }),
    ]
    const r = conciliar(movs, p)
    // "DIF.CAMBIO DEBITO" empieza con "DIF.CAMBIO" → ajuste_propio
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("ajuste_propio")
  })
})

// ─── Suite 7: Tipos no clasificados ──────────────────────────────────────────

describe("Motor — tipos no clasificados", () => {
  it("marca como tipo_no_clasificado cuando el tipo no encaja en ninguna regla", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania", tipo_original: "TIPO_DESCONOCIDO_XYZ", importe_ars: 10000 }),
    ]
    const r = conciliar(movs, plantilla())
    expect(r.movimientos.find(m => m.id_unico === "c1")!.estado).toBe("tipo_no_clasificado")
  })
})

// ─── Suite 8: Match agrupado (Nivel 4) ───────────────────────────────────────

describe("Motor — match agrupado (nivel 4)", () => {
  it("detecta combinación N-a-1 cuando múltiples movimientos suman al importe del lado 1", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "PAGO", importe_ars: 60000, fecha: new Date("2024-05-10") }),
      mov({ id_unico: "c2", origen: "compania",    tipo_original: "PAGO", importe_ars: 90000, fecha: new Date("2024-05-11") }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "PAGO", importe_ars: 150000,fecha: new Date("2024-05-12") }),
    ]
    const r = conciliar(movs, plantilla())
    expect(r.sugerencias_agrupadas.length).toBeGreaterThan(0)
    const sug = r.sugerencias_agrupadas[0]
    expect(sug.movs_lado_n).toContain("c1")
    expect(sug.movs_lado_n).toContain("c2")
    expect(sug.mov_lado_1).toBe("x1")
  })

  it("no genera sugerencia agrupada si la diferencia supera la tolerancia", () => {
    const movs: MovimientoNorm[] = [
      mov({ id_unico: "c1", origen: "compania",    tipo_original: "PAGO", importe_ars: 60000, fecha: new Date("2024-05-10") }),
      mov({ id_unico: "c2", origen: "compania",    tipo_original: "PAGO", importe_ars: 90000, fecha: new Date("2024-05-11") }),
      mov({ id_unico: "x1", origen: "contraparte", tipo_original: "PAGO", importe_ars: 152000,fecha: new Date("2024-05-12") }),
    ]
    const r = conciliar(movs, plantilla())
    const sugConX1 = r.sugerencias_agrupadas.filter(s => s.mov_lado_1 === "x1")
    expect(sugConX1.length).toBe(0)
  })
})

// ─── Suite 9: Resumen ─────────────────────────────────────────────────────────

describe("Motor — resumen de conciliación", () => {
  it("el resumen cuenta correctamente conciliados y pendientes", () => {
    const movs: MovimientoNorm[] = [
      movClave({ id_unico: "c1", origen: "compania",    tipo_original: "FAC", importe_ars: 100000, comprobante: "F001" }),
      movClave({ id_unico: "x1", origen: "contraparte", tipo_original: "FC",  importe_ars: 100000, comprobante: "F001" }),
      movClave({ id_unico: "c2", origen: "compania",    tipo_original: "FAC", importe_ars: 200000, comprobante: "F002" }),
      // x2 no existe → c2 queda pendiente
    ]
    const r = conciliar(movs, plantilla())
    expect(r.resumen.conciliados).toBe(1)   // un PAR conciliado (el resumen divide /2)
    expect(r.resumen.pendientes_compania).toBe(1)  // c2
    expect(r.resumen.pendientes_contraparte).toBe(0)
  })

  it("resultado vacío cuando no hay movimientos", () => {
    const r = conciliar([], plantilla())
    expect(r.movimientos.length).toBe(0)
    expect(r.sugerencias_agrupadas.length).toBe(0)
  })
})

describe("D003 — seguridad de coincidencias individuales",()=>{
  const pago=(id:string,origen:"compania"|"contraparte",importe_ars:number,extra:Partial<MovimientoNorm>={})=>mov({id_unico:id,origen,tipo_original:"PAGO",importe_ars,...extra})
  it("no cruza monedas explícitas",()=>{
    expect(conciliar([pago("a","compania",100),pago("b","contraparte",100,{moneda:"USD",importe_usd:100})],plantilla()).decisiones).toHaveLength(0)
  })
  it("no equipara signos opuestos",()=>{
    expect(conciliar([pago("a","compania",100),pago("b","contraparte",-100)],plantilla()).decisiones).toHaveLength(0)
  })
  it("no ignora USD discrepante con ARS igual",()=>{
    expect(conciliar([pago("a","compania",100,{importe_usd:10}),pago("b","contraparte",100,{importe_usd:20})],plantilla()).decisiones).toHaveLength(0)
  })
  it("no selecciona por orden cuando hay empate de fecha",()=>{
    expect(conciliar([pago("a","compania",100),pago("b","contraparte",100),pago("c","contraparte",100)],plantilla()).decisiones).toHaveLength(0)
  })
  it("elige el único duplicado de clave con importe correcto sin depender del orden",()=>{
    const rows=[movClave({id_unico:"a",origen:"compania",tipo_original:"FAC",importe_ars:100,comprobante:"F1"}),movClave({id_unico:"b",origen:"contraparte",tipo_original:"FC",importe_ars:200,comprobante:"F1"}),movClave({id_unico:"c",origen:"contraparte",tipo_original:"FC",importe_ars:100,comprobante:"F1"})]
    for(const input of [rows,[...rows].reverse()])expect(conciliar(input,plantilla()).decisiones[0]?.mov_contraparte_id_unico).toBe("c")
  })
  it("no acepta fecha inválida",()=>{
    expect(conciliar([pago("a","compania",100,{fecha:new Date(NaN)}),pago("b","contraparte",100)],plantilla()).decisiones).toHaveLength(0)
  })
})

describe("D003 — grupos sin reutilización y con certeza monetaria",()=>{
  const p=(id:string,origen:"compania"|"contraparte",importe_ars:number,extra:Partial<MovimientoNorm>={})=>mov({id_unico:id,origen,tipo_original:"PAGO",importe_ars,...extra})
  it("detecta un grupo inequívoco en ambas orientaciones",()=>{
    for(const lado of ["compania","contraparte"] as const){
      const otro=lado==="compania"?"contraparte":"compania"
      const rows=[p("a",lado,60),p("b",lado,40),p("c",otro,100)]
      const r=conciliar(rows,plantilla())
      expect(r.sugerencias_agrupadas).toHaveLength(1)
      expect(r.sugerencias_agrupadas[0].movs_lado_n).toEqual(["a","b"])
      expect(r.sugerencias_agrupadas[0].mov_lado_1).toBe("c")
      expect(conciliar([...rows].reverse(),plantilla()).sugerencias_agrupadas).toEqual(r.sugerencias_agrupadas)
    }
  })
  it("descarta grupos que compiten por las mismas filas",()=>{
    expect(conciliar([p("a","compania",60),p("b","compania",40),p("c","contraparte",100),p("d","contraparte",100)],plantilla()).sugerencias_agrupadas).toHaveLength(0)
  })
  it("descarta combinaciones alternativas para el mismo objetivo",()=>{
    expect(conciliar([p("a","compania",60),p("b","compania",40),p("c","compania",40),p("d","contraparte",100)],plantilla()).sugerencias_agrupadas).toHaveLength(0)
  })
  it("no agrupa signos opuestos, monedas incompatibles o fechas ausentes",()=>{
    for(const extra of [{importe_ars:-60},{moneda:"USD" as const,importe_usd:60},{fecha:null}]){
      expect(conciliar([p("a","compania",60,extra),p("b","compania",40),p("c","contraparte",100)],plantilla()).sugerencias_agrupadas).toHaveLength(0)
    }
  })
  it("exige que el total USD también coincida",()=>{
    const rows=[p("a","compania",60,{importe_usd:6}),p("b","compania",40,{importe_usd:4}),p("c","contraparte",100,{importe_usd:11})]
    expect(conciliar(rows,plantilla()).sugerencias_agrupadas).toHaveLength(0)
  })
})

describe("D004 decision evidence",()=>{
 it("records actual rule, tolerance and reciprocal uniqueness",()=>{
  const r=conciliar([movClave({id_unico:"a",origen:"compania",tipo_original:"FAC",importe_ars:100,comprobante:"A"}),movClave({id_unico:"b",origen:"contraparte",tipo_original:"FC",importe_ars:100,comprobante:"A"}),movClave({id_unico:"c",origen:"contraparte",tipo_original:"FC",importe_ars:200,comprobante:"A"})],plantilla())
  expect(r.decisiones[0].evidencia).toMatchObject({regla_id:"factura",tolerancia_ars:1,tolerancia_usd:0.01,unicidad_reciproca:true,ventana_dias:null})
  expect(r.decisiones[0].candidatos_descartados).toEqual([{id:"c",motivo:"importe_fuera_de_tolerancia"}])
 })
})

describe("D005 — incomplete group search fails closed",()=>{
 const p=(id:string,origen:"compania"|"contraparte",importe_ars:number)=>mov({id_unico:id,origen,tipo_original:"PAGO",importe_ars})
 it("suppresses reverse suggestions when the opposite search exceeds the row cap",()=>{
  const rows=[p("target","compania",100),p("x1","contraparte",60),p("x2","contraparte",40),...Array.from({length:25},(_,i)=>p("extra"+i,"compania",1000+i*10))]
  for(const input of [rows,[...rows].reverse()]) expect(conciliar(input,plantilla()).sugerencias_agrupadas).toHaveLength(0)
 })
 it("suppresses earlier candidate when a later search exhausts its node budget",()=>{
  const rows=[p("small1","compania",60),p("small2","compania",40),...Array.from({length:23},(_,i)=>p("large"+i,"compania",1000+i*10)),p("a-small","contraparte",100),p("z-large","contraparte",100000)]
  expect(conciliar(rows,plantilla()).sugerencias_agrupadas).toHaveLength(0)
 })
})

describe("D005 accepted group evidence and summary",()=>{
 const p=(id:string,origen:"compania"|"contraparte",importe_ars:number)=>mov({id_unico:id,origen,tipo_original:"PAGO",importe_ars})
 it("counts one group and three movements, leaves the original immutable",()=>{
  const r=conciliar([p("a","compania",60),p("b","compania",40),p("c","contraparte",100)],plantilla())
  const id=r.sugerencias_agrupadas[0].id_unico
  const before=JSON.stringify(r)
  const n=aceptarAgrupacion(r,id,new Set())!
  expect(n.resumen).toMatchObject({conciliados:1,coincidencias_individuales:0,grupos_conciliados:1,movimientos_conciliados:3,pendientes_compania:0,pendientes_contraparte:0})
  expect(JSON.stringify(r)).toBe(before)
  expect(aceptarAgrupacion(n,id,new Set([id]))).toBeNull()
  expect(aceptarAgrupacion(n,id,new Set())).toBeNull()
 })
 it("counts an independent pair plus a group without fractional totals",()=>{
  const r=conciliar([p("a","compania",60),p("b","compania",40),p("c","contraparte",100),p("d","compania",200),p("e","contraparte",200)],plantilla())
  const n=aceptarAgrupacion(r,r.sugerencias_agrupadas[0].id_unico,new Set())!
  expect(n.resumen).toMatchObject({conciliados:2,coincidencias_individuales:1,grupos_conciliados:1,movimientos_conciliados:5})
 })
 it("rejects unknown or overlapping already matched groups",()=>{
  const r=conciliar([p("a","compania",60),p("b","compania",40),p("c","contraparte",100)],plantilla())
  expect(aceptarAgrupacion(r,"missing",new Set())).toBeNull()
  const id=r.sugerencias_agrupadas[0].id_unico
  const modified={...r,movimientos:r.movimientos.map(m=>m.id_unico==="a"?{...m,estado:"conciliado" as const}:m)}
  expect(aceptarAgrupacion(modified,id,new Set())).toBeNull()
 })
})


// D006: deterministic scale baseline; timing is informational, correctness is mandatory.
describe("D006 — escala de coincidencias por clave", () => {
  for (const pairs of [500, 2500, 5000]) {
    it(`preserva coincidencias individuales con ${pairs * 2} movimientos`, () => {
      const input = Array.from({ length: pairs }, (_, i) => [
        movClave({ id_unico: `c-${i}`, origen: "compania", tipo_original: "FAC", importe_ars: 1000 + i, comprobante: `DOC-${i}` }),
        movClave({ id_unico: `x-${i}`, origen: "contraparte", tipo_original: "FC", importe_ars: 1000 + i, comprobante: `DOC-${i}` }),
      ]).flat()
      const config = plantilla()
      const start = performance.now()
      const result = conciliar(input, config)
      const elapsed = performance.now() - start
      expect(result.movimientos).toHaveLength(pairs * 2)
      const byId = new Map(result.movimientos.map(m => [m.id_unico, m]))
      expect(byId.size).toBe(pairs * 2)
      for (let i = 0; i < pairs; i++) {
        expect(byId.get(`c-${i}`)?.estado).toBe("conciliado")
        expect(byId.get(`c-${i}`)?.match_id).toBe(`x-${i}`)
        expect(byId.get(`x-${i}`)?.match_id).toBe(`c-${i}`)
      }
      console.log(`D006 SCALE rows=${pairs * 2} elapsed_ms=${elapsed.toFixed(2)}`)
    }, 30000)
  }
})


describe("D006 — escala importe/fecha y ambigüedad", () => {
  for (const pairs of [500, 2500, 5000]) {
    for (const scenario of ["unique", "unmatched", "ambiguous"] as const) {
      it(`${scenario}: ${pairs * 2} movimientos`, () => {
        const input = Array.from({ length: pairs }, (_, i) => [
          mov({ id_unico: `c-${i}`, origen: "compania", tipo_original: "PAGO", importe_ars: scenario === "ambiguous" ? 1000 : 1000 + i * 10 }),
          mov({ id_unico: `x-${i}`, origen: "contraparte", tipo_original: "PAGO", importe_ars: scenario === "ambiguous" ? 1000 : 1000 + i * 10 + (scenario === "unmatched" ? 5 : 0) }),
        ]).flat()
        const config = plantilla()
        const start = performance.now()
        const result = conciliar(input, config)
        const elapsed = performance.now() - start
        expect(result.movimientos).toHaveLength(pairs * 2)
        const byId = new Map(result.movimientos.map(m => [m.id_unico, m]))
        expect(byId.size).toBe(pairs * 2)
        for (let i = 0; i < pairs; i++) {
          const c = byId.get(`c-${i}`)
          const x = byId.get(`x-${i}`)
          if (scenario === "unique") {
            expect(c?.estado).toBe("conciliado")
            expect(c?.match_id).toBe(x?.id_unico)
            expect(x?.match_id).toBe(c?.id_unico)
          } else {
            expect(c?.estado).toBe("pendiente")
            expect(x?.estado).toBe("pendiente")
            expect(c?.match_id).toBeFalsy()
            expect(x?.match_id).toBeFalsy()
          }
        }
        if (scenario !== "unique") expect(result.sugerencias_agrupadas).toHaveLength(0)
        console.log(`D006 SCALE_AMOUNT scenario=${scenario} rows=${pairs * 2} elapsed_ms=${elapsed.toFixed(2)}`)
      }, 30000)
    }
  }
})

describe("D006 — evidencia de unicidad y límites de agrupación",()=>{
 const p=(id:string,origen:"compania"|"contraparte",importe_ars:number,day=15)=>mov({id_unico:id,origen,tipo_original:"PAGO",importe_ars,fecha:new Date(Date.UTC(2024,4,day))})
 it("preserva el conteo completo de candidatos de un par aceptado",()=>{
  const rows=[p("a","compania",100),p("b","contraparte",100),p("c","contraparte",100,16),p("d","contraparte",100,17)]
  for(const input of [rows,[...rows].reverse()]){
   const r=conciliar(input,plantilla())
   expect(r.decisiones).toHaveLength(1)
   expect(r.decisiones[0]).toMatchObject({mov_compania_id_unico:"a",mov_contraparte_id_unico:"b",candidatos_evaluados:3,evidencia:{unicidad_reciproca:true,distancia_dias:0}})
  }
 })
 it("no corta ante empate de distancia positiva si existe candidato exacto posterior",()=>{
  const rows=[p("a","compania",100),p("b","contraparte",100,14),p("c","contraparte",100,16),p("d","contraparte",100)]
  expect(conciliar(rows,plantilla()).decisiones[0]).toMatchObject({mov_contraparte_id_unico:"d",candidatos_evaluados:3})
 })
 it("rechaza empate recíproco aunque la búsqueda directa sea única",()=>{
  const r=conciliar([p("a","compania",100),p("b","compania",100),p("c","contraparte",100)],plantilla())
  expect(r.decisiones).toHaveLength(0)
 })
 for(const n of [5,25,26]){
  it(`mide límite de agrupación con ${n} candidatos`,()=>{
   const rows=[p("a","compania",60),p("b","compania",40),...Array.from({length:n-2},(_,i)=>p("extra"+i,"compania",1000+i*10)),p("target","contraparte",100)]
   const start=performance.now()
   const r=conciliar(rows,plantilla())
   const elapsed=performance.now()-start
   expect(r.sugerencias_agrupadas).toHaveLength(n<=25?1:0)
   if(n<=25)expect(r.sugerencias_agrupadas[0].movs_lado_n).toEqual(["a","b"])
   console.log(`D006 GROUP candidates=${n} elapsed_ms=${elapsed.toFixed(2)}`)
  })
 }
})
