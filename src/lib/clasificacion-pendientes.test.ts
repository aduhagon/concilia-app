import {describe,it,expect} from "vitest"
import {causaPorAtajo,opcionesPendiente,clasificacionNuevaValida,clasificacionGuardadaValida,claveCategoriaGuardada,categoriaGuardada,movimientoGuardable} from "./clasificacion-pendientes"
import {controlGuardado} from "./d004-revision"
import {armarPapelConciliacion} from "./papel-conciliacion"
import {exportarResultadoExcel} from "./excel-parser"
import * as XLSX from "xlsx"
import type {MovimientoResultado,ResultadoConciliacion,SaldosBilaterales} from "@/types"

const a={id_unico:"a",origen:"compania",importe_ars:100,importe_usd:10,estado:"pendiente",tipo_original:"FAC",comprobante_raw:"A"} as MovimientoResultado
const b={id_unico:"b",origen:"contraparte",importe_ars:40,importe_usd:4,estado:"pendiente",tipo_original:"FAC",comprobante_raw:"B"} as MovimientoResultado
const saldo={inicial_compania_ars:0,inicial_compania_usd:0,inicial_contraparte_ars:0,inicial_contraparte_usd:0,final_compania_ars:100,final_compania_usd:10,final_contraparte_ars:40,final_contraparte_usd:4,tc_cierre:0} as SaldosBilaterales
const r={movimientos:[a,b],resumen:{}} as ResultadoConciliacion
describe("D008 posterioridad por libro de origen",()=>{
 it("exposes only compatible choices and consistent shortcuts",()=>{
  expect(opcionesPendiente("compania")).toEqual(["posterior_contraparte","no_contraparte","arrastre"])
  expect(opcionesPendiente("contraparte")).toEqual(["pendiente_msu","posterior_msu","arrastre"])
  for(const origen of ["compania","contraparte"] as const) for(const k of ["1","2","3"])expect(clasificacionNuevaValida(origen,causaPorAtajo(origen,k))).toBe(true)
 })
 it("uses each actual origin sign for both currencies without reversing the total",()=>{
  const p=armarPapelConciliacion(r,saldo,[],{a:"posterior_contraparte",b:"posterior_msu"})
  expect(p.composicion.posterior_contraparte).toMatchObject({movimientos:[a],total_ars:100,total_usd:10})
  expect(p.composicion.posterior_msu).toMatchObject({movimientos:[b],total_ars:-40,total_usd:-4})
  expect(p.diferencia_sin_explicar_ars).toBe(0);expect(p.diferencia_sin_explicar_usd).toBe(0)
  const old=armarPapelConciliacion(r,saldo,[],{a:"posterior_msu",b:"posterior_contraparte"})
  expect(old.composicion.sin_clasificar.movimientos).toEqual([a,b])
  expect(old.diferencia_explicada_ars).toBe(0)
 })
 it("keeps both legacy origin/status values and saved monetary control unchanged",()=>{
  const movimientos=[{origen:"compania" as const,estado_conciliacion:"posterior_msu",importe_ars:100,importe_usd:10},{origen:"contraparte" as const,estado_conciliacion:"posterior_contraparte",importe_ars:40,importe_usd:4}]
  const before=JSON.stringify(movimientos)
  expect(controlGuardado({saldo_final_compania_ars:100,saldo_final_compania_usd:10,saldo_final_contraparte_ars:40,saldo_final_contraparte_usd:4,diferencia_final_ars:0,ajustes_manuales:[]},movimientos,true)).toMatchObject({ok:true,ars:0,usd:0,legados:2})
  for(const m of movimientos){
   expect(clasificacionGuardadaValida(m.origen,m.estado_conciliacion)).toBe(true)
   expect(movimientoGuardable(m)).toBe(false)
   expect(categoriaGuardada(claveCategoriaGuardada(m.origen,m.estado_conciliacion))).toEqual({causa:m.estado_conciliacion,legada:true})
  }
  expect(claveCategoriaGuardada("compania","posterior_contraparte")).not.toBe(claveCategoriaGuardada("contraparte","posterior_contraparte"))
  expect(JSON.stringify(movimientos)).toBe(before)
 })
 it("exports corrected cause codes separately from the engine status, never exporting legacy causes on new drafts",()=>{
  const read=(clasificacion:import("@/types").ClasificacionPendientes)=>XLSX.read(exportarResultadoExcel(r,{clasificacion}),{type:"array"})
  const wb=read({a:"posterior_contraparte",b:"posterior_msu"})
  expect(wb.Sheets.Movimientos.I2.v).toBe("pendiente")
  expect(wb.Sheets.Movimientos.K2.v).toBe("posterior_contraparte")
  expect(wb.Sheets.Movimientos.K3.v).toBe("posterior_msu")
  expect(wb.Sheets["Pend. Compañía"].K2.v).toBe("posterior_contraparte")
  expect(wb.Sheets["Pend. Contraparte"].K2.v).toBe("posterior_msu")
  const old=read({a:"posterior_msu",b:"posterior_contraparte"})
  expect(old.Sheets.Movimientos.K2?.v??"").toBe("")
  expect(old.Sheets.Movimientos.K3?.v??"").toBe("")
 })
})
