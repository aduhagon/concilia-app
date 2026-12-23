import { describe, expect, it } from "vitest"
import { presentarDiferencia } from "./diferencia-dashboard"

describe("D006 dashboard: diferencia monetaria", () => {
  it.each([[0, "✓ $0"], [-0, "✓ $0"], [0.01, "0,01"], [-0.01, "-0,01"], [0.99, "0,99"], [-0.99, "-0,99"], [150.25, "150,25"], [0.001, "0,00"]] as const)("preserva %s", (valor, texto) => {
    expect(presentarDiferencia(valor)).toEqual({ cero: valor === 0, texto })
  })
  it.each([null, undefined, NaN, Infinity, -Infinity])("no confunde ausencia o invalidez con cero: %s", valor => {
    expect(presentarDiferencia(valor)).toEqual({ cero: false, texto: "—" })
  })
})
