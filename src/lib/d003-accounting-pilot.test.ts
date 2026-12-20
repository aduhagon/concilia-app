import { describe, it, expect } from "vitest"
import * as XLSX from "xlsx"
import { leerExcel, normalizarCompania, normalizarContraparte } from "./excel-parser"
import { conciliar, aceptarAgrupacion } from "./motor-conciliacion"
import { armarPapelConciliacion } from "./papel-conciliacion"
import type { PlantillaProveedor, ConstructorClave } from "@/types"

const clave:ConstructorClave={tipo:"visual",operaciones:[{op:"campo",valor:"ref"}]}
const plantilla:PlantillaProveedor={
 id:"pilot",contraparte_id:"synthetic",
 mapeo_compania:{fecha:"fecha",tipo:"tipo",comprobante:"ref",importe_ars:"ars",importe_usd:"usd",moneda:"moneda"},
 mapeo_contraparte:{fecha:"fecha",tipo:"tipo",comprobante:"ref",importe:"ars",moneda:"moneda"},
 tipos_sin_contraparte_compania:[],tipos_sin_contraparte_externa:[],
 config:{tolerancia_importe:0.01,ventana_dias_default:3,moneda_separada:true},
 reglas_tipos:[
 {id:"factura",label:"Factura",tipo_compania:["FAC"],tipo_contraparte:["FAC"],metodo_match:"clave",clave_compania:clave,clave_contraparte:clave,prioridad:1},
 {id:"pago",label:"Pago",tipo_compania:["PAGO"],tipo_contraparte:["PAGO"],metodo_match:"importe_fecha",ventana_dias:3,prioridad:2}
 ]
}
type Row={fecha:string,tipo:string,ref:string,ars:number|string,moneda:string,usd?:number}
const row=(ref:string,ars:number|string,tipo="FAC",fecha="2026-12-10",moneda="ARS"):Row=>({ref,ars,tipo,fecha,moneda,usd:0})
async function xlsx(rows:Row[],name:string){
 const wb=XLSX.utils.book_new()
 XLSX.utils.book_append_sheet(wb,XLSX.utils.json_to_sheet(rows),"Fixture")
 const bytes=XLSX.write(wb,{bookType:"xlsx",type:"array"}) as ArrayBuffer
 return leerExcel(new File([bytes],name))
}
async function ejecutar(a:Row[],b:Row[],config:PlantillaProveedor=plantilla){
 const [left,right]=await Promise.all([xlsx(a,"company.xlsx"),xlsx(b,"supplier.xlsx")])
 const movs=[...normalizarCompania(left.filas,config.mapeo_compania),...normalizarContraparte(right.filas,config.mapeo_contraparte)]
 const r=conciliar(movs,config)
 expect(r.movimientos).toHaveLength(a.length+b.length)
 expect(new Set(r.movimientos.map(m=>m.id_unico)).size).toBe(a.length+b.length)
 const used=r.decisiones.flatMap(d=>[d.mov_compania_id_unico,d.mov_contraparte_id_unico])
 expect(new Set(used).size).toBe(used.length)
 return r
}
describe("D003 reproducible accounting workbook pilot",()=>{
 it("measures precision, recall and conservation against a known mixed ledger",async()=>{
  const a=[row("F1","1.234,56"),row("F2",200),row("DUP",300),row("DUP",300),row("X",777,"PAGO"),row("U",50,"UNKNOWN"),row("P",60,"PAGO"),row("Q",40,"PAGO")]
  const b=[row("F1","1234.56"),row("F2",200),row("DUP",300),row("Y",-777,"PAGO"),row("R",100,"PAGO")]
  const r=await ejecutar(a,b)
  const expected=new Set(["cmp_0:cont_0","cmp_1:cont_1"])
  const actual=r.decisiones.map(d=>d.mov_compania_id_unico+":"+d.mov_contraparte_id_unico)
  const tp=actual.filter(x=>expected.has(x)).length,fp=actual.length-tp,fn=expected.size-tp
  expect({tp,fp,fn}).toEqual({tp:2,fp:0,fn:0})
  expect(r.sugerencias_agrupadas.map(s=>({n:s.movs_lado_n,one:s.mov_lado_1}))).toEqual([{n:["cmp_6","cmp_7"],one:"cont_4"}])
  expect(r.movimientos.find(m=>m.id_unico==="cmp_5")?.estado).toBe("tipo_no_clasificado")
  console.log("D003 PILOT: rows=13, individual TP=2 FP=0 FN=0, unique grouped suggestion=1, unknown retained=1")
 })
 it("rejects malformed amount instead of importing a fabricated zero",async()=>{
  await expect(ejecutar([row("F1","125abc")],[row("F1",125)])).rejects.toThrow(/fila de datos 1/)
 })
 it("keeps a duplicate ambiguity unresolved in either input order",async()=>{
  for(const a of [[row("D",100),row("D",100)],[row("D",100),row("D",100)].reverse()]){
   const r=await ejecutar(a,[row("D",100)])
   expect(r.decisiones).toHaveLength(0)
   expect(r.movimientos.every(m=>m.estado==="pendiente")).toBe(true)
  }
 })
 it("does not match a payment with an impossible date",async()=>{
  const r=await ejecutar([row("A",100,"PAGO","31/02/2026")],[row("B",100,"PAGO")])
  expect(r.decisiones).toHaveLength(0)
 })
})

describe("D003 bilateral currency workbook evidence",()=>{
 const config:PlantillaProveedor={...plantilla,mapeo_contraparte:{...plantilla.mapeo_contraparte,importe_usd:"usd"}}
 const invoice=(ref:string,ars:number,usd:number):Row=>({...row(ref,ars,"FAC","2026-12-10","USD"),usd})
 it("separates equal USD with different local valuation from actual USD discrepancy",async()=>{
   const a=[invoice("EXACT",100000,100),invoice("FX",100000,100),invoice("REAL",100000,100),invoice("NEG",-100000,-100)]
   const b=[invoice("EXACT",100000,100),invoice("FX",105000,100),invoice("REAL",100000,120),invoice("NEG",-105000,-100)]
   const r=await ejecutar(a,b,config)
   const byId=(id:string)=>r.movimientos.find(m=>m.id_unico===id)!
   expect(byId("cmp_0")).toMatchObject({estado:"conciliado",diferencia_ars:0,diferencia_usd:0})
   expect(byId("cmp_1")).toMatchObject({estado:"conciliado_dif_ars",diferencia_ars:-5000,diferencia_usd:0})
   expect(byId("cmp_2")).toMatchObject({estado:"conciliado_dif_real",diferencia_ars:0,diferencia_usd:-20})
   expect(byId("cmp_3")).toMatchObject({estado:"conciliado_dif_ars",diferencia_ars:5000,diferencia_usd:0})
   expect(r.decisiones).toHaveLength(4)
 })
 it("does not infer an exchange rate for a single USD amount",async()=>{
   const r=await ejecutar([invoice("USD",0,100)],[row("USD",100,"FAC","2026-12-10","USD")])
   expect(r.movimientos.find(m=>m.id_unico==="cont_0")).toMatchObject({importe_ars:0,importe_usd:100,estado:"conciliado"})
 })
 it("does not classify explicit ARS versus USD as exact even if magnitudes coincide",async()=>{
   const r=await ejecutar([row("MIX",100)],[row("MIX",100,"FAC","2026-12-10","USD")])
   expect(r.decisiones).toHaveLength(0)
 })
})

describe("D005 synthetic acceptance: workbook to accounting paper",()=>{
 it("conserves a pair, a manually accepted group and a classified pending movement",async()=>{
  const r=await ejecutar([row("F",200),row("A",60,"PAGO"),row("B",40,"PAGO"),row("P",25,"FAC")],[row("F",200),row("C",100,"PAGO")])
  expect(r.decisiones).toHaveLength(1)
  expect(r.sugerencias_agrupadas).toHaveLength(1)
  const n=aceptarAgrupacion(r,r.sugerencias_agrupadas[0].id_unico,new Set())!
  expect(n.resumen).toMatchObject({total_compania:4,total_contraparte:2,conciliados:2,coincidencias_individuales:1,grupos_conciliados:1,movimientos_conciliados:5,pendientes_compania:1,pendientes_contraparte:0,saldo_compania_ars:325,saldo_contraparte_ars:300})
  const saldos={inicial_compania_ars:1000,inicial_contraparte_ars:1000,inicial_compania_usd:0,inicial_contraparte_usd:0,final_compania_ars:1325,final_contraparte_ars:1300,final_compania_usd:0,final_contraparte_usd:0,tc_cierre:1}
  const sin=armarPapelConciliacion(n,saldos,[],{})
  expect(sin.diferencia_sin_explicar_ars).toBe(25)
  const papel=armarPapelConciliacion(n,saldos,[],{cmp_3:"no_contraparte"})
  expect(papel).toMatchObject({diferencia_esperada_ars:25,diferencia_explicada_ars:25,diferencia_sin_explicar_ars:0,diferencia_sin_explicar_usd:0,control_integridad:{ok:true}})
  console.log("D005 PILOT: 6 XLSX rows; 1 pair, 1 accepted group, 1 classified pending; independent opening 1000/1000, closing 1325/1300, explained 25, residual 0")
 })
 it("does not conceal grouped ARS residual within configured tolerance",async()=>{
  const cfg={...plantilla,config:{...plantilla.config,tolerancia_importe:1}}
  const r=await ejecutar([row("A",60,"PAGO"),row("B",40,"PAGO")],[row("C",100.5,"PAGO")],cfg)
  expect(r.sugerencias_agrupadas).toHaveLength(1)
  const n=aceptarAgrupacion(r,r.sugerencias_agrupadas[0].id_unico,new Set())!
  const papel=armarPapelConciliacion(n,{inicial_compania_ars:0,inicial_contraparte_ars:0,inicial_compania_usd:0,inicial_contraparte_usd:0,final_compania_ars:100,final_contraparte_ars:100.5,final_compania_usd:0,final_contraparte_usd:0,tc_cierre:1},[],{})
  expect(papel.diferencia_sin_explicar_ars).toBe(-0.5)
 })
 it("rejects invalid configuration before matching",async()=>{
  for(const bad of [-1,NaN,Infinity]){
   await expect(ejecutar([row("F",100)],[row("F",100)],{...plantilla,config:{...plantilla.config,tolerancia_importe:bad}})).rejects.toThrow(/Tolerancia monetaria/)
  }
 })
})
