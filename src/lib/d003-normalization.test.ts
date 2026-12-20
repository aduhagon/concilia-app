import {describe,it,expect} from "vitest"
import {parsearNumero,parsearFecha} from "./excel-parser"
describe("D003 strict source normalization",()=>{
  it.each([[1234.56,1234.56],["1.234,56",1234.56],["1234.56",1234.56],["1,234.56",1234.56],["-1.234,56",-1234.56],["1.234",1234],["",0],[null,0]])("parses %s without changing value",(input,expected)=>expect(parsearNumero(input)).toBe(expected))
  it.each(["125abc","abc","1.2.3","1,2,3",Infinity,NaN,true])("rejects invalid amount %s",input=>expect(()=>parsearNumero(input)).toThrow())
  it.each(["31/02/2026","2026-02-30","29/02/2025","2026-01-01junk",60])("rejects impossible date %s",input=>expect(parsearFecha(input)).toBeNull())
  it.each(["29/02/2024","2026-12-20","20-12-26"])("accepts valid date %s",input=>expect(parsearFecha(input)).not.toBeNull())
})
