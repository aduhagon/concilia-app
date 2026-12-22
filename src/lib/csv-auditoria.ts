// Preserve CSV structure and neutralize spreadsheet formulas in untrusted text.
export function serializarCsvAuditoria(filas: readonly (readonly (string | number)[])[]): string {
  return filas.map(fila => fila.map(valor => {
    let texto = String(valor)
    if (typeof valor === "string" && (/^[\s\uFEFF]*[=+\-@＝＋－＠]/u.test(texto) || /^[\t\r\n]/.test(texto))) {
      texto = "'" + texto
    }
    return '"' + texto.replace(/"/g, '""') + '"'
  }).join(",")).join("\r\n")
}
