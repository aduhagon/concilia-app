import type {PlantillaProveedor} from "@/types"
import type {ResultadoExcel} from "./excel-parser"
export function validarArchivosImportacion(cmp:ResultadoExcel,cont:ResultadoExcel,p:PlantillaProveedor):string[]{
 const errores:string[]=[]
 const check=(nombre:string,archivo:ResultadoExcel,campos:Record<string,string|null|undefined>)=>{
  if(!archivo.filas.length){errores.push(nombre+": archivo sin movimientos");return}
  const columnas=new Set(archivo.columnas)
  for(const [label,campo] of Object.entries(campos)){
   if(campo===undefined||campo===null)continue
   if(!campo.trim())errores.push(nombre+": falta configurar "+label)
   else if(!columnas.has(campo))errores.push(nombre+": falta columna "+campo+" ("+label+")")
  }
 }
 const a=p.mapeo_compania,b=p.mapeo_contraparte
 check("Compañía",cmp,{fecha:a.fecha??"",tipo:a.tipo??"",comprobante:a.comprobante??"",ARS:a.importe_ars??"",USD:a.importe_usd||null,moneda:a.moneda||null,descripcion:a.descripcion||null})
 const bilateral=!!b.importe_a_favor_cliente||!!b.importe_a_favor_contraparte
 check("Contraparte",cont,{fecha:b.fecha??"",tipo:b.tipo??"",comprobante:b.comprobante??"",importe:bilateral?null:b.importe??"",favor_cliente:bilateral?b.importe_a_favor_cliente??"":null,favor_contraparte:bilateral?b.importe_a_favor_contraparte??"":null,USD:b.importe_usd||null,moneda:b.moneda||null,descripcion:b.descripcion||null})
 if(a.importe_usd&&a.importe_usd===a.importe_ars)errores.push("Compañía: columnas ARS y USD deben ser distintas")
 if(b.importe_usd&&(b.importe_usd===b.importe||b.importe_usd===b.importe_a_favor_cliente||b.importe_usd===b.importe_a_favor_contraparte))errores.push("Contraparte: la columna USD no puede reutilizar otra columna de importe")
 if(bilateral&&b.importe_a_favor_cliente&&b.importe_a_favor_cliente===b.importe_a_favor_contraparte)errores.push("Contraparte: columnas a favor y en contra deben ser distintas")
 return errores
}
