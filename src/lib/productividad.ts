export function resumirPropuestas(movimientos: readonly { estado: string }[]) {
  const total = movimientos.length
  const exactos = movimientos.filter(m => m.estado === "conciliado").length
  return { total, exactos, revision: total - exactos }
}
