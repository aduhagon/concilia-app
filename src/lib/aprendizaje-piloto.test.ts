import {describe,it,expect} from "vitest"
import {evaluarHistorico,type CasoPiloto} from "./aprendizaje-piloto"
import {diagnosticarMemoria,type Voto} from "./aprendizaje"
const r=(mes:number,overrides:Partial<CasoPiloto>={}):CasoPiloto=>({
 organizacion:"g",cuenta:"a",contraparte:"cp",caso:"case"+mes,periodo:2026*12+mes,origen:"compania",
 tipo_original:"FAC",tipo_normalizado:"factura",moneda:"ARS",signo_ars:1,signo_usd:0,causa:"posterior_contraparte",
 corteDecision:`2026-${String(mes).padStart(2,"0")}-10T00:00:00Z`,aprobadoEn:`2026-${String(mes).padStart(2,"0")}-20T00:00:00Z`,
 firmaVigente:true,aprobacionIndependiente:true,verdadIndependiente:false,...overrides
})
const base=[r(1),r(2),r(3)]
const target=r(4,{verdadIndependiente:true})
describe("D008.1 offline chronological pilot",()=>{
 it("returns unavailable ratios for empty input",()=>expect(evaluarHistorico([])).toMatchObject({precision:null,cobertura:null,sugerencias:0,muestraSuficiente:false}))
 it("replays only earlier approved periods and measures errors",()=>{
  expect(evaluarHistorico([...base,target])).toMatchObject({precision:1,cobertura:1,aciertos:1,sugerencias:1,muestraSuficiente:false})
  expect(evaluarHistorico([...base,{...target,causa:"no_contraparte"}])).toMatchObject({precision:0,falsosPositivos:1})
 })
 it("does not use signatures on or after the decision cutoff",()=>{
  for(const aprobadoEn of ["2026-04-10T00:00:00Z","2026-04-11T00:00:00Z"])expect(evaluarHistorico([r(1),r(2),r(3,{aprobadoEn}),target])).toMatchObject({sugerencias:0,abstenciones:1})
 })
 it("never uses same period and respects organization/account/party",()=>{
  for(const change of [{organizacion:"other"},{cuenta:"other"},{contraparte:"other"},{periodo:target.periodo}])
   expect(evaluarHistorico([r(1),r(2),r(3,change),target])).toMatchObject({sugerencias:0})
 })
 it("requires valid signatures and independently established reference outcomes",()=>{
  expect(evaluarHistorico([r(1),r(2),r(3,{firmaVigente:false}),target])).toMatchObject({sugerencias:0})
  expect(evaluarHistorico([r(1),r(2),r(3,{aprobacionIndependiente:false}),target])).toMatchObject({sugerencias:0})
  expect(evaluarHistorico([...base,{...target,verdadIndependiente:false}])).toMatchObject({objetivos:0,precision:null})
 })
 it("deduplicates identical cases, rejects contradictions, abstains on conflicting vote",()=>{
  expect(evaluarHistorico([...base,target,target])).toMatchObject({objetivos:1,sugerencias:1})
  expect(()=>evaluarHistorico([...base,target,{...target,causa:"no_contraparte"}])).toThrow("contradictoria")
  expect(evaluarHistorico([...base,r(3,{caso:"different",causa:"arrastre"}),target])).toMatchObject({sugerencias:0})
 })
 it("excludes incompatible historical truth and abstains on contaminated history",()=>{
  const legacy=r(3,{caso:"legacy",causa:"posterior_msu"})
  expect(evaluarHistorico([...base,legacy,target])).toMatchObject({fuentesElegibles:4,excluidosLegados:1,objetivos:1,sugerencias:0,abstenciones:1})
  expect(evaluarHistorico([...base,{...target,causa:"posterior_msu"}])).toMatchObject({objetivos:0,excluidosLegados:1,precision:null})
 })
 it("rejects over-wide scope and exposes unavailable results",()=>{
  const many=Array.from({length:5001},(_,i)=>r(1,{caso:"extra"+i,tipo_original:"t"+i}))
  expect(evaluarHistorico([...many,...base,target])).toMatchObject({objetivos:1,sugerencias:0,excesoLimite:1,cobertura:0})
 })
 it("rejects malformed dates and raw fields",()=>{
  expect(()=>evaluarHistorico([{...target,comprobante:"raw"}])).toThrow()
  expect(()=>evaluarHistorico([{...target,corteDecision:"2026-04-31T00:00:00Z"}])).toThrow()
 })
 it("measures sample threshold without misrepresenting independent pattern groups",()=>{
  const sample=Array.from({length:30},(_,i)=>({...target,caso:"t"+i}))
  expect(evaluarHistorico([...base,...sample])).toMatchObject({sugerencias:30,gruposPrediccion:1,puertaPrecision:true})
 })
})
describe("D008.1 memory maturity",()=>{
 it("distinguishes mature, insufficient and conflicting patterns",()=>{
  const v=(periodo:number,tipo_original="FAC",causa="posterior_contraparte"):Voto=>({origen:"compania",tipo_original,tipo_normalizado:"factura",moneda:"ARS",signo_ars:1,signo_usd:0,periodo,causa})
  expect(diagnosticarMemoria([v(1),v(2),v(3),v(1,"A"),v(2,"B"),v(3,"B","no_contraparte")])).toMatchObject({periodos:3,patrones:3,maduros:1,insuficientes:1,conflictos:1})
 })
})
