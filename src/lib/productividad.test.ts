import { describe, it, expect } from "vitest"
import { resumirPropuestas } from "./productividad"
describe("propuestas iniciales", () => {
 it("counts rows rather than pairs and separates differences", () => {
  expect(resumirPropuestas(["conciliado","conciliado","conciliado_dif_ars","conciliado_dif_real","pendiente","ajuste_propio","tipo_no_clasificado"].map(estado=>({estado})))).toEqual({total:7,exactos:2,revision:5})
 })
 it("handles empty input", () => { expect(resumirPropuestas([])).toEqual({total:0,exactos:0,revision:0}) })
})
