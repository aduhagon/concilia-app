// Node 24, no dependency install, isolated synthetic controls.
// Import the actual source modules, resolving their extensionless relative TS imports.
import assert from "node:assert/strict"
import {registerHooks} from "node:module"
import {existsSync} from "node:fs"
import {fileURLToPath} from "node:url"
registerHooks({resolve(spec,ctx,next){
 if (spec.startsWith(".") && !/\.[a-z]+$/i.test(spec) && ctx.parentURL?.startsWith("file:")){
  const target=new URL(spec+".ts",ctx.parentURL)
  if(existsSync(fileURLToPath(target)))return next(target.href,ctx)
 }
 return next(spec,ctx)
}})
const {opcionesPendiente,causaPorAtajo,movimientoGuardable,clasificacionGuardadaValida,claveCategoriaGuardada,categoriaGuardada}=await import("../../src/lib/clasificacion-pendientes.ts")
const {armarPapelConciliacion}=await import("../../src/lib/papel-conciliacion.ts")
const {controlGuardado}=await import("../../src/lib/d004-revision.ts")
const {sugerirCausa}=await import("../../src/lib/aprendizaje.ts")
const {evaluarHistorico}=await import("../../src/lib/aprendizaje-piloto.ts")
const a={id_unico:"a",origen:"compania",estado:"pendiente",importe_ars:100,importe_usd:10},b={id_unico:"b",origen:"contraparte",estado:"pendiente",importe_ars:40,importe_usd:4}
const saldo={inicial_compania_ars:0,inicial_compania_usd:0,inicial_contraparte_ars:0,inicial_contraparte_usd:0,final_compania_ars:100,final_compania_usd:10,final_contraparte_ars:40,final_contraparte_usd:4,tc_cierre:0}
assert.deepEqual(opcionesPendiente("compania"),["posterior_contraparte","no_contraparte","arrastre"])
assert.deepEqual(opcionesPendiente("contraparte"),["pendiente_msu","posterior_msu","arrastre"])
for(const [origen,causas] of [["compania",["posterior_contraparte","no_contraparte","arrastre"]],["contraparte",["pendiente_msu","posterior_msu","arrastre"]]]){
 for(const [i,c] of causas.entries()){
  assert.equal(causaPorAtajo(origen,String(i+1)),c)
  assert.equal(movimientoGuardable({origen,estado_conciliacion:c}),true)
 }
}
for(const [origen,estado_conciliacion] of [["compania","posterior_msu"],["contraparte","posterior_contraparte"],["compania","pendiente_msu"],["contraparte","no_contraparte"]])assert.equal(movimientoGuardable({origen,estado_conciliacion}),false)
console.log("PASS 1: origin-specific options, shortcuts and write guard")
const result={movimientos:[a,b]}
const p=armarPapelConciliacion(result,saldo,[],{a:"posterior_contraparte",b:"posterior_msu"})
assert.equal(p.composicion.posterior_contraparte.total_ars,100)
assert.equal(p.composicion.posterior_msu.total_ars,-40)
assert.equal(p.diferencia_sin_explicar_ars,0);assert.equal(p.diferencia_sin_explicar_usd,0)
assert.equal(armarPapelConciliacion(result,saldo,[],{a:"posterior_msu",b:"posterior_contraparte"}).composicion.sin_clasificar.movimientos.length,2)
console.log("PASS 2: new paper classification, signed ARS/USD and inverted-pair abstention")
const old=[{...a,estado_conciliacion:"posterior_msu"},{...b,estado_conciliacion:"posterior_contraparte"}],before=JSON.stringify(old)
const c=controlGuardado({saldo_final_compania_ars:100,saldo_final_compania_usd:10,saldo_final_contraparte_ars:40,saldo_final_contraparte_usd:4,diferencia_final_ars:0,ajustes_manuales:[]},old,true)
assert.equal(c.ok,true);assert.equal(c.legados,2)
for(const m of old){assert.equal(clasificacionGuardadaValida(m.origen,m.estado_conciliacion),true);assert.equal(categoriaGuardada(claveCategoriaGuardada(m.origen,m.estado_conciliacion)).legada,true)}
assert.notEqual(claveCategoriaGuardada("compania","posterior_contraparte"),claveCategoriaGuardada("contraparte","posterior_contraparte"));assert.equal(JSON.stringify(old),before)
console.log("PASS 3: both historical combinations preserved, monetary result and category isolation")
const patron={origen:"compania",tipo_original:"FAC",tipo_normalizado:"factura",moneda:"ARS",signo_ars:1,signo_usd:0}
for(const [origen,ok,legacy] of [["compania","posterior_contraparte","posterior_msu"],["contraparte","posterior_msu","posterior_contraparte"]]){
 const pat={...patron,origen}
 const votes=[1,2,3].map(periodo=>({...pat,periodo,causa:ok}))
 assert.equal(sugerirCausa(pat,votes).causa,ok)
 assert.equal(sugerirCausa(pat,[...votes,{...pat,periodo:4,causa:legacy}]),null)
 assert.equal(sugerirCausa(pat,votes.map(v=>({...v,causa:legacy}))),null)
}
console.log("PASS 4: supervised suggestions on both origins, legacy-only and conflicting sets blocked")
const r=(mes,changes={})=>({...patron,organizacion:"g",cuenta:"a",contraparte:"c",caso:"c"+mes,periodo:2026*12+mes,causa:"posterior_contraparte",corteDecision:`2026-0${mes}-10T00:00:00Z`,aprobadoEn:`2026-0${mes}-20T00:00:00Z`,firmaVigente:true,aprobacionIndependiente:true,verdadIndependiente:false,...changes})
const target=r(4,{verdadIndependiente:true}),base=[r(1),r(2),r(3)]
assert.equal(evaluarHistorico([...base,target]).precision,1)
const pilot=evaluarHistorico([...base,r(3,{caso:"old",causa:"posterior_msu"}),target])
assert.equal(pilot.excluidosLegados,1);assert.equal(pilot.sugerencias,0);assert.equal(pilot.abstenciones,1)
assert.equal(evaluarHistorico([...base,{...target,causa:"posterior_msu"}]).objetivos,0)
console.log("PASS 5: walk-forward excludes legacy targets and abstains on contaminated history")
