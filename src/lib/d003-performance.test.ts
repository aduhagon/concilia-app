import {describe,it,expect} from "vitest"
import {performance} from "node:perf_hooks"
import {conciliar} from "./motor-conciliacion"
import type {MovimientoNorm,PlantillaProveedor} from "@/types"
const config:PlantillaProveedor={id:"perf",contraparte_id:"synthetic",mapeo_compania:{fecha:"",tipo:"",comprobante:"",importe_ars:""},mapeo_contraparte:{fecha:"",tipo:"",comprobante:"",importe:""},tipos_sin_contraparte_compania:[],tipos_sin_contraparte_externa:[],config:{tolerancia_importe:0.01,ventana_dias_default:3,moneda_separada:true},reglas_tipos:[{id:"p",label:"Pago",tipo_compania:["PAGO"],tipo_contraparte:["PAGO"],metodo_match:"importe_fecha",ventana_dias:3,prioridad:1}]}
function row(i:number,origen:"compania"|"contraparte",amount:number):MovimientoNorm{return {id_unico:origen+"_"+i,origen,fecha:new Date("2026-12-10"),tipo_original:"PAGO",tipo_normalizado:null,regla_id:null,comprobante_raw:"",clave_calculada:null,importe_ars:amount,importe_usd:0,moneda:"ARS",descripcion:"",raw:{}}}
describe("D003 performance and correctness",()=>{
 for(const n of [1000,5000,10000,50000]){
  it("preserves all "+n+" movements and pairs under distinct-amount load",()=>{
   const rows=Array.from({length:n/2},(_,i)=>[row(i,"compania",100+10*i),row(i,"contraparte",100+10*i)]).flat()
   const start=performance.now(),r=conciliar(rows,config),elapsed=performance.now()-start
   expect(r.movimientos).toHaveLength(n);expect(r.decisiones).toHaveLength(n/2)
   expect(r.decisiones.every(d=>d.mov_compania_id_unico.split("_")[1]===d.mov_contraparte_id_unico.split("_")[1])).toBe(true)
   expect(new Set(r.decisiones.flatMap(d=>[d.mov_compania_id_unico,d.mov_contraparte_id_unico])).size).toBe(n)
   console.log("D003 PERF distinct rows="+n+" pairs="+r.decisiones.length+" ms="+elapsed.toFixed(1))
  },30000)
 }
 it("does not select arbitrary pairs under equal-amount collisions",()=>{
  const rows=Array.from({length:500},(_,i)=>[row(i,"compania",100),row(i,"contraparte",100)]).flat()
  const start=performance.now(),r=conciliar(rows,config)
  expect(r.movimientos).toHaveLength(1000);expect(r.decisiones).toHaveLength(0)
  expect(r.movimientos.every(m=>m.estado==="pendiente")).toBe(true)
  console.log("D003 PERF collisions rows=1000 pairs=0 ms="+(performance.now()-start).toFixed(1))
 },30000)
})

describe("D003 independent USD performance",()=>{
 it("preserves 50000 USD-only movements despite identical ARS zero",()=>{
  const n=50000
  const usd=(i:number,side:"compania"|"contraparte"):MovimientoNorm=>({...row(i,side,0),importe_usd:100+10*i,moneda:"USD"})
  const rows=Array.from({length:n/2},(_,i)=>[usd(i,"compania"),usd(i,"contraparte")]).flat()
  const start=performance.now(),r=conciliar(rows,config),elapsed=performance.now()-start
  expect(r.movimientos).toHaveLength(n);expect(r.decisiones).toHaveLength(n/2)
  expect(r.decisiones.every(d=>d.mov_compania_id_unico.split("_")[1]===d.mov_contraparte_id_unico.split("_")[1])).toBe(true)
  expect(new Set(r.decisiones.flatMap(d=>[d.mov_compania_id_unico,d.mov_contraparte_id_unico])).size).toBe(n)
  console.log("D003 PERF USD-only rows="+n+" pairs="+r.decisiones.length+" ms="+elapsed.toFixed(1))
 },30000)
 it("does not ignore the second currency when using the narrower index",()=>{
  const usd=(i:number,side:"compania"|"contraparte",ars:number,amount:number):MovimientoNorm=>({...row(i,side,ars),importe_usd:amount,moneda:"USD"})
  const r=conciliar([usd(1,"compania",100,10),usd(1,"contraparte",101,10),usd(2,"contraparte",100,11)],config)
  expect(r.decisiones).toHaveLength(0)
 })
})
