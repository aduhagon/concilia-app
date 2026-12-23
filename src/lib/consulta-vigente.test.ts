import { describe, expect, it, vi } from "vitest"
import { iniciarConsultaVigente } from "./consulta-vigente"

function diferida() {
  let resolve!: (value: string) => void
  let reject!: (error: Error) => void
  const promise = new Promise<string>((a, b) => { resolve = a; reject = b })
  return { promise, resolve, reject }
}
describe("consulta vigente", () => {
  it.each(["success", "failure"] as const)("ignora respuesta obsoleta %s después de una vigente", async modo => {
    const vieja = diferida(), nueva = diferida()
    const callbacks = { success: vi.fn(), failure: vi.fn(), settled: vi.fn() }
    const cancelar = iniciarConsultaVigente(() => vieja.promise, callbacks)
    cancelar()
    iniciarConsultaVigente(() => nueva.promise, callbacks)
    nueva.resolve("vigente")
    await nueva.promise
    if (modo === "success") vieja.resolve("obsoleta")
    else vieja.reject(new Error("obsoleto"))
    await vieja.promise.catch(() => {})
    expect(callbacks.success.mock.calls).toEqual([["vigente"]])
    expect(callbacks.failure).not.toHaveBeenCalled()
    expect(callbacks.settled).toHaveBeenCalledTimes(1)
  })
  it("notifica fallo vigente y finaliza", async () => {
    const d = diferida()
    const callbacks = { success: vi.fn(), failure: vi.fn(), settled: vi.fn() }
    iniciarConsultaVigente(() => d.promise, callbacks)
    const error = new Error("vigente")
    d.reject(error)
    await d.promise.catch(() => {})
    expect(callbacks.failure).toHaveBeenCalledWith(error)
    expect(callbacks.success).not.toHaveBeenCalled()
    expect(callbacks.settled).toHaveBeenCalledTimes(1)
  })
})
