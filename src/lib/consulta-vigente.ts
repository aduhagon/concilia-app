export function iniciarConsultaVigente<T>(consultar: () => Promise<T>, callbacks: {
  success: (data: T) => void
  failure: (error: unknown) => void
  settled: () => void
}): () => void {
  let vigente = true
  void (async () => {
    try {
      const data = await consultar()
      if (vigente) callbacks.success(data)
    } catch (error) {
      if (vigente) callbacks.failure(error)
    } finally {
      if (vigente) callbacks.settled()
    }
  })()
  return () => { vigente = false }
}
