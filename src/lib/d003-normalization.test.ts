import {describe,it,expect} from "vitest"
import {parsearNumero,parsearFecha,normalizarContraparte} from "./excel-parser"
describe("D003 strict source normalization",()=>{
  it.each([[1234.56,1234.56],["1.234,56",1234.56],["1234.56",1234.56],["1,234.56",1234.56],["-1.234,56",-1234.56],["1.234",1234],["",0],[null,0]])("parses %s without changing value",(input,expected)=>expect(parsearNumero(input)).toBe(expected))
  it.each(["125abc","abc","1.2.3","1,2,3",Infinity,NaN,true])("rejects invalid amount %s",input=>expect(()=>parsearNumero(input)).toThrow())
  it.each(["31/02/2026","2026-02-30","29/02/2025","2026-01-01junk",60])("rejects impossible date %s",input=>expect(parsearFecha(input)).toBeNull())
  it.each(["29/02/2024","2026-12-20","20-12-26"])("accepts valid date %s",input=>expect(parsearFecha(input)).not.toBeNull())
})

describe("D003 counterparty independent currencies",()=>{
  const m={fecha:"fecha",tipo:"tipo",comprobante:"ref",importe:"ars",moneda:"moneda"}
  const row={fecha:"2026-12-10",tipo:"FAC",ref:"F1",ars:100,usd:10,moneda:"USD"}
  it("separates explicitly mapped bilateral amounts",()=>{
    expect(normalizarContraparte([row],{...m,importe_usd:"usd"})[0]).toMatchObject({importe_ars:100,importe_usd:10,moneda:"USD"})
  })
  it("routes single USD amount to USD rather than pesos",()=>{
    expect(normalizarContraparte([row],m)[0]).toMatchObject({importe_ars:0,importe_usd:100})
  })
  it("retains single ARS legacy amount",()=>{
    expect(normalizarContraparte([{...row,moneda:"ARS"}],m)[0]).toMatchObject({importe_ars:100,importe_usd:0})
  })
  it("allows explicit USD sign inversion",()=>{
    expect(normalizarContraparte([row],{...m,importe_usd:"usd",importe_usd_invertir:true})[0].importe_usd).toBe(-10)
  })
  it("rejects reuse of one source column for both amounts",()=>{
    expect(()=>normalizarContraparte([row],{...m,importe_usd:"ars"})).toThrow(/distintas/)
  })
})
