import type {ClasificacionPendientes,PapelConciliacion} from "@/types"
import type {ResultadoConciliacionConLog} from "./motor-conciliacion"
export function resumirExcepciones(r:ResultadoConciliacionConLog,p:PapelConciliacion,c:ClasificacionPendientes,aceptadas:ReadonlySet<string>,rechazadas:ReadonlySet<string>){
 const sinCausa=r.movimientos.filter(m=>m.estado==="pendiente"&&!(m.origen==="compania"?["posterior_msu","no_contraparte","arrastre"]:["pendiente_msu","posterior_contraparte","arrastre"]).includes(c[m.id_unico]??"")).length
 const sinRegla=r.movimientos.filter(m=>m.estado==="tipo_no_clasificado").length
 const agrupaciones=r.sugerencias_agrupadas.filter(s=>!aceptadas.has(s.id_unico)&&!rechazadas.has(s.id_unico)).length
 const diferenciasReales=r.movimientos.filter(m=>m.estado==="conciliado_dif_real").length
 const diferenciasValoracion=r.movimientos.filter(m=>m.estado==="conciliado_dif_ars").length
 const ajustesInvalidos=p.control_integridad?.ajustes_invalidos.length??0
 const controlOk=p.control_integridad?.ok===true&&Number.isFinite(p.diferencia_sin_explicar_ars)&&Number.isFinite(p.diferencia_sin_explicar_usd)&&Math.abs(p.diferencia_sin_explicar_ars)<0.01&&Math.abs(p.diferencia_sin_explicar_usd)<0.01&&sinCausa===0&&sinRegla===0
 return {sinCausa,sinRegla,agrupaciones,diferenciasReales,diferenciasValoracion,ajustesInvalidos,controlOk}
}
