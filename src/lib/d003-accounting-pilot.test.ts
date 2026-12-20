import { describe, it, expect } from "vitest"
import * as XLSX from "xlsx"
import { leerExcel, normalizarCompania, normalizarContraparte } from "./excel-parser"
import { conciliar } from "./motor-conciliacion"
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
async function ejecutar(a:Row[],b:Row[]){
 const [left,right]=await Promise.all([xlsx(a,"company.xlsx"),xlsx(b,"supplier.xlsx")])
 const movs=[...normalizarCompania(left.filas,plantilla.mapeo_compania),...normalizarContraparte(right.filas,plantilla.mapeo_contraparte)]
 const r=conciliar(movs,plantilla)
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
