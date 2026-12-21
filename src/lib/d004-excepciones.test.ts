import {describe,it,expect} from "vitest"
import {resumirExcepciones} from "./d004-excepciones"
import type {ResultadoConciliacionConLog} from "./motor-conciliacion"
import type {PapelConciliacion} from "@/types"
const r={movimientos:[{id_unico:"a",origen:"compania",estado:"pendiente"},{id_unico:"b",origen:"contraparte",estado:"tipo_no_clasificado"},{id_unico:"c",estado:"conciliado_dif_real"}],sugerencias_agrupadas:[{id_unico:"g1"},{id_unico:"g2"}]} as ResultadoConciliacionConLog
const p={diferencia_sin_explicar_ars:0,diferencia_sin_explicar_usd:0,control_integridad:{ok:true,ajustes_invalidos:[]}} as unknown as PapelConciliacion
describe("D004 exception dashboard",()=>{
 it("separates unresolved causes, rules and reviewed suggestions",()=>{
  expect(resumirExcepciones(r,p,{},new Set(["g1"]),new Set())).toMatchObject({sinCausa:1,sinRegla:1,agrupaciones:1,diferenciasReales:1,controlOk:false})
 })
 it("does not count incompatible classification as explained",()=>{
  expect(resumirExcepciones(r,p,{a:"pendiente_msu"},new Set(),new Set()).sinCausa).toBe(1)
 })
 it("never reports balance consistency without integrity evidence",()=>{
  const empty={...r,movimientos:[],sugerencias_agrupadas:[]}
  expect(resumirExcepciones(empty,{...p,control_integridad:undefined},{},new Set(),new Set()).controlOk).toBe(false)
  expect(resumirExcepciones(empty,p,{},new Set(),new Set()).controlOk).toBe(true)
 })
})
