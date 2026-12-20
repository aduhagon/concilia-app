import {describe,it,expect} from "vitest"
import {armarPapelConciliacion} from "./papel-conciliacion"
import type {MovimientoResultado,ResultadoConciliacion,SaldosBilaterales} from "@/types"
const row=(id:string,origen:"compania"|"contraparte",importe_ars:number,importe_usd=0,estado:MovimientoResultado["estado"]="pendiente")=>({id_unico:id,origen,importe_ars,importe_usd,estado} as MovimientoResultado)
const saldo=(ars:number,usd=0):SaldosBilaterales=>({inicial_compania_ars:0,inicial_compania_usd:0,inicial_contraparte_ars:0,inicial_contraparte_usd:0,final_compania_ars:ars,final_compania_usd:usd,final_contraparte_ars:0,final_contraparte_usd:0,tc_cierre:0})
const result=(...movimientos:MovimientoResultado[])=>({movimientos} as ResultadoConciliacion)
describe("D003 paper evidence and signed differences",()=>{
 it("does not silently explain unclassified pending",()=>{
  const r=armarPapelConciliacion(result(row("a","compania",100)),saldo(100),[],{})
  expect(r.composicion.sin_clasificar.movimientos).toHaveLength(1)
  expect(r.diferencia_explicada_ars).toBe(0);expect(r.diferencia_sin_explicar_ars).toBe(100)
 })
 it("uses company minus counterparty independently by currency",()=>{
  const r=armarPapelConciliacion(result(row("a","compania",100,10),row("b","contraparte",40,4)),saldo(60,6),[],{a:"no_contraparte",b:"pendiente_msu"})
  expect(r.diferencia_explicada_ars).toBe(60);expect(r.diferencia_explicada_usd).toBe(6)
  expect(r.diferencia_sin_explicar_ars).toBe(0);expect(r.diferencia_sin_explicar_usd).toBe(0)
 })
 it("keeps unknown types and incompatible classifications visible",()=>{
  const r=armarPapelConciliacion(result(row("a","compania",100,0,"tipo_no_clasificado"),row("b","contraparte",40)),saldo(60),[],{a:"no_contraparte",b:"no_contraparte"})
  expect(r.composicion.sin_clasificar.movimientos).toHaveLength(2);expect(r.diferencia_explicada_ars).toBe(0)
 })
 it("does not double count matched entries",()=>{
  const r=armarPapelConciliacion(result(row("a","compania",100,0,"conciliado"),row("b","contraparte",100,0,"conciliado")),saldo(0),[],{a:"no_contraparte",b:"pendiente_msu"})
  expect(r.diferencia_explicada_ars).toBe(0)
 })
})
