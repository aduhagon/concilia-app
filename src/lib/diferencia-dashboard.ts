export function presentarDiferencia(valor: number | null | undefined): { cero: boolean; texto: string } {
  if (valor == null || !Number.isFinite(valor)) return { cero: false, texto: "—" }
  if (valor === 0) return { cero: true, texto: "✓ $0" }
  return { cero: false, texto: valor.toLocaleString("es-AR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) }
}
