import { describe, it, expect } from "vitest"
import { sugerirCausa, type Patron, type Voto } from "./aprendizaje"
const p: Patron = {origen:"compania",tipo_original:"FAC",tipo_normalizado:"factura",moneda:"ARS",signo_ars:1,signo_usd:0}
const vote=(periodo:number,causa="posterior_contraparte",overrides:Partial<Patron>={}):Voto=>({...p,...overrides,periodo,causa})
describe("D008 deterministic cause suggestions",()=>{
 it("abstains on lack of independent periods",()=>expect(sugerirCausa(p,[vote(1),vote(1),vote(1)])).toBeNull())
 it("emits explanation and observed consistency for independent unanimous periods",()=>expect(sugerirCausa(p,[vote(1),vote(2),vote(3)])).toMatchObject({causa:"posterior_contraparte",periodos:3,confianza:100}))
 it("abstains on contradictory periods",()=>expect(sugerirCausa(p,[vote(1),vote(2),vote(3,"no_contraparte")])).toBeNull())
 it("abstains on contradictory rows in same period",()=>expect(sugerirCausa(p,[vote(1),vote(2),vote(3),vote(3,"no_contraparte")])).toBeNull())
 it("never transfers evidence between feature patterns",()=>expect(sugerirCausa(p,[vote(1),vote(2),vote(3,"posterior_contraparte",{moneda:"USD"})])).toBeNull())
 it("rejects incompatible causes and incomplete patterns",()=>{
  expect(sugerirCausa(p,[vote(1,"pendiente_msu"),vote(2,"pendiente_msu"),vote(3,"pendiente_msu")])).toBeNull()
  expect(sugerirCausa({...p,tipo_normalizado:""},[vote(1),vote(2),vote(3)])).toBeNull()
 })
 it("learns both corrected sides, abstains on legacy-only or mixed evidence",()=>{
  const ext={...p,origen:"contraparte" as const}
  expect(sugerirCausa(ext,[1,2,3].map(n=>vote(n,"posterior_msu",ext)))).toMatchObject({causa:"posterior_msu",periodos:3})
  expect(sugerirCausa(p,[1,2,3].map(n=>vote(n,"posterior_msu")))).toBeNull()
  expect(sugerirCausa(p,[vote(1),vote(2),vote(3),vote(4,"posterior_msu")])).toBeNull()
  expect(sugerirCausa(ext,[1,2,3].map(n=>vote(n,"posterior_msu",ext)).concat(vote(4,"posterior_contraparte",ext)))).toBeNull()
 })
 it("does not mutate votes or input",()=>{const votes=[vote(1),vote(2),vote(3)];const before=JSON.stringify({p,votes});sugerirCausa(p,votes);expect(JSON.stringify({p,votes})).toBe(before)})
})
