import {describe,it,expect} from "vitest"
import {validarArchivosImportacion} from "./d004-importacion"
import type {PlantillaProveedor} from "@/types"
const p={mapeo_compania:{fecha:"Fecha",tipo:"Tipo",comprobante:"Ref",importe_ars:"ARS",importe_usd:"USD"},mapeo_contraparte:{fecha:"Fecha",tipo:"Tipo",comprobante:"Ref",importe:"Total"}} as PlantillaProveedor
const archivo=(columnas:string[])=>({columnas,filas:[Object.fromEntries(columnas.map(c=>[c,1]))]})
const a=archivo(["Fecha","Tipo","Ref","ARS","USD"]),b=archivo(["Fecha","Tipo","Ref","Total"])
describe("D004 import preflight",()=>{
 it("accepts complete mapped columns",()=>expect(validarArchivosImportacion(a,b,p)).toEqual([]))
 it("rejects missing configured USD before normalization",()=>expect(validarArchivosImportacion(archivo(["Fecha","Tipo","Ref","ARS"]),b,p)).toContain("Compañía: falta columna USD (USD)"))
 it("rejects empty counterparty workbook",()=>expect(validarArchivosImportacion(a,{columnas:[],filas:[]},p)).toContain("Contraparte: archivo sin movimientos"))
 it("rejects duplicate amount mappings",()=>expect(validarArchivosImportacion(a,b,{...p,mapeo_compania:{...p.mapeo_compania,importe_usd:"ARS"}})).toContain("Compañía: columnas ARS y USD deben ser distintas"))
 it("rejects partial debit credit mapping",()=>expect(validarArchivosImportacion(a,b,{...p,mapeo_contraparte:{...p.mapeo_contraparte,importe_a_favor_cliente:"Total"}})).toContain("Contraparte: falta configurar favor_contraparte"))
})
