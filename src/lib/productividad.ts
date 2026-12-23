export function resumirPropuestas(movimientos: readonly { estado: string }[]) {
  const total = movimientos.length
  const exactos = movimientos.filter(m => m.estado === "conciliado").length
  return { total, exactos, revision: total - exactos }
}

export function intervaloActivo(desde: number, ahora: number, ultima: number | null, visible: boolean, enfocado: boolean) {
  if (!visible || !enfocado || ultima === null) return 0
  return Math.max(0, Math.min(ahora, ultima + 60000) - Math.max(desde, ultima))
}
export function compararEsfuerzo(manual: string, actual: string) {
  if (!manual.trim() || !actual.trim()) return null
  const m = Number(manual), a = Number(actual)
  if (!Number.isFinite(m) || !Number.isFinite(a) || m <= 0 || a < 0) return null
  return { horas: (m-a)/60, reduccion: (m-a)/m*100 }
}
