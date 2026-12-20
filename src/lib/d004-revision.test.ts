import {describe,it,expect} from "vitest"
import {controlGuardado,esExcepcion,siguienteAccion} from "./d004-revision"
const c={saldo_final_compania_ars:100,saldo_final_contraparte_ars:100,saldo_final_compania_usd:10,saldo_final_contraparte_usd:10,diferencia_final_ars:0,ajustes_manuales:[]}
const m={origen:"compania" as const,estado_conciliacion:"conciliado",importe_ars:100,importe_usd:10}
describe("D004 saved review",()=>{
 it("does not treat absent USD or truncated reading as zero",()=>{
  expect(controlGuardado({...c,saldo_final_compania_usd:null},[m],true).ok).toBe(false)
  expect(controlGuardado(c,[m],false).ars).toBeNull()
 })
 it("checks both currencies",()=>{
  expect(controlGuardado(c,[m],true).ok).toBe(true)
  expect(controlGuardado({...c,saldo_final_compania_usd:11},[m],true).ok).toBe(false)
 })
 it("does not present matched rows as exceptions",()=>expect(esExcepcion(m)).toBe(false))
 it("requires independent supervisor",()=>{
  const r={estado:"cerrado_operativo",usuario_id:"a",cerrado_por:"a",aprobado_por:null,reabierto_fecha:null}
  expect(siguienteAccion({id:"a",rol:"supervisor",activo:true,primer_login:false},r)).toContain("independiente")
  expect(siguienteAccion({id:"b",rol:"supervisor",activo:true,primer_login:false},r)).toContain("revisar evidencia")
 })
})
