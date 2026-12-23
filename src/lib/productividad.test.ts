import { describe, it, expect } from "vitest"
import { resumirPropuestas } from "./productividad"
describe("propuestas iniciales", () => {
 it("counts rows rather than pairs and separates differences", () => {
  expect(resumirPropuestas(["conciliado","conciliado","conciliado_dif_ars","conciliado_dif_real","pendiente","ajuste_propio","tipo_no_clasificado"].map(estado=>({estado})))).toEqual({total:7,exactos:2,revision:5})
 })
 it("handles empty input", () => { expect(resumirPropuestas([])).toEqual({total:0,exactos:0,revision:0}) })
})

import { intervaloActivo, compararEsfuerzo } from "./productividad"
describe("D007 revisión activa", () => {
  it("excluye inactividad y limita la ventana", () => {
    expect(intervaloActivo(0, 90000, 0, true, true)).toBe(60000)
    expect(intervaloActivo(60000, 90000, 0, true, true)).toBe(0)
    expect(intervaloActivo(0, 1000, 500, true, true)).toBe(500)
  })
  it("excluye falta de foco, visibilidad o interacción", () => {
    expect(intervaloActivo(0, 1000, 0, false, true)).toBe(0)
    expect(intervaloActivo(0, 1000, 0, true, false)).toBe(0)
    expect(intervaloActivo(0, 1000, null, true, true)).toBe(0)
  })
})
describe("D007 comparación", () => {
  it("calcula mejora, igualdad y deterioro", () => {
    expect(compararEsfuerzo("90","30")).toEqual({horas:1,reduccion:60/90*100})
    expect(compararEsfuerzo("60","60")).toEqual({horas:0,reduccion:0})
    expect(compararEsfuerzo("60","120")).toEqual({horas:-1,reduccion:-100})
  })
  it("rechaza datos inválidos", () => {
    for (const [m,a] of [["","10"],["0","10"],["60",""],["60","-1"],["Infinity","10"]]) expect(compararEsfuerzo(m,a)).toBeNull()
  })
})
