import {describe,it,expect} from "vitest"
import {leerPaginas,rangoPagina} from "./d004-paginacion"
describe("D004 complete read and paging",()=>{
 it("reads 2501 rows despite a server response cap of 300",async()=>{
  const rows=Array.from({length:2501},(_,i)=>({id:String(i)}))
  const r=await leerPaginas(async(a,b)=>({data:rows.slice(a,Math.min(b+1,a+300)),error:null,count:rows.length}))
  expect(r.complete).toBe(true);expect(r.rows).toEqual(rows)
 })
 it("fails closed on duplicate or changing count",async()=>{
  expect((await leerPaginas(async()=>({data:[{id:"a"}],error:null,count:2}))).complete).toBe(false)
  expect((await leerPaginas(async(a)=>({data:[{id:String(a)}],error:null,count:a?3:2}))).complete).toBe(false)
 })
 it("clamps pages after filtering and allows last row",()=>{
  expect(rangoPagina(501,10,50)).toMatchObject({desde:500,hasta:501,paginas:11})
  expect(rangoPagina(12,10,50)).toMatchObject({desde:0,hasta:12,pagina:0})
 })
})
