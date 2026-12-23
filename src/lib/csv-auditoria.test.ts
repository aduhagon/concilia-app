import { describe, expect, it } from "vitest"
import { serializarCsvAuditoria } from "./csv-auditoria"

describe("CSV auditoría", () => {
  it("escapa comillas, comas y saltos sin romper columnas", () => {
    expect(serializarCsvAuditoria([[1, 'a,"b"\nc'], [2, "normal"]])).toBe('"1","a,""b""\nc"\r\n"2","normal"')
  })
  it.each(["=1+1", "+1", "-1", "@SUM(A1)", "  =1", "\ttexto", "\rtexto", "\ntexto", "＝1", "\uFEFF=1"])("neutraliza texto %j", valor => {
    expect(serializarCsvAuditoria([[valor]])).toBe('"\'' + valor + '"')
  })
  it("conserva números y texto ordinario", () => {
    expect(serializarCsvAuditoria([[-1, "a-b", ""]])).toBe('"-1","a-b",""')
  })
})
