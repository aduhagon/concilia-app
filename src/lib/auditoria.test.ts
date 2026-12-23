import { afterEach, describe, expect, it, vi } from "vitest"
import type { SupabaseClient } from "@supabase/supabase-js"
import { registrar } from "./auditoria"

function fixture() {
  const getUser = vi.fn().mockResolvedValue({ data: { user: { id: "actor", email: "actor@example.test" } }, error: null })
  const insert = vi.fn().mockResolvedValue({ error: null })
  const from = vi.fn().mockReturnValue({ insert })
  const client = { auth: { getUser }, from } as unknown as SupabaseClient
  const log = vi.spyOn(console, "error").mockImplementation(() => {})
  return { getUser, insert, from, client, log }
}
afterEach(() => vi.restoreAllMocks())
describe("registro de auditoría", () => {
  it("registra identidad autenticada y evento", async () => {
    const f = fixture()
    await registrar(f.client, { accion: "login" })
    expect(f.from).toHaveBeenCalledWith("auditoria")
    expect(f.insert).toHaveBeenCalledWith(expect.objectContaining({ usuario_id: "actor", usuario_email: "actor@example.test", accion: "login" }))
    expect(f.log).not.toHaveBeenCalled()
  })
  it.each([null, new Error("auth")])("no escribe sin identidad válida: %s", async error => {
    const f = fixture()
    f.getUser.mockResolvedValue({ data: { user: null }, error })
    await expect(registrar(f.client, { accion: "login" })).resolves.toBeUndefined()
    expect(f.from).not.toHaveBeenCalled()
    expect(f.log).toHaveBeenCalledTimes(1)
  })
  it.each(["returned", "rejected"])("informa error de inserción %s sin interrumpir", async mode => {
    const f = fixture()
    const error = new Error("insert")
    if (mode === "returned") f.insert.mockResolvedValue({ error })
    else f.insert.mockRejectedValue(error)
    await expect(registrar(f.client, { accion: "login" })).resolves.toBeUndefined()
    expect(f.log).toHaveBeenCalledWith("[auditoria] Error al registrar:", error)
  })
})
