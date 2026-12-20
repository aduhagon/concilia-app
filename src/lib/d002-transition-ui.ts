// Presentation checks mirror the server's D002 transition conditions; the RPC remains authoritative.
export type TransitionActor = { id: string; rol: string; activo: boolean; primer_login: boolean }
export type TransitionRecord = {
  estado: string; usuario_id: string | null; cerrado_por: string | null;
  aprobado_por: string | null; reabierto_fecha: string | null
}
export type SignatureRecord = { tipo_firma: string; usuario_id: string; firmado_en: string; usuario_nombre: string | null }

export function transitionPermissions(actor: TransitionActor | null, record: TransitionRecord) {
  const eligible = !!actor && actor.activo === true && actor.primer_login === false
  const supervisor = eligible && (actor!.rol === "supervisor" || actor!.rol === "admin")
  return {
    close: eligible && (supervisor || actor!.rol === "operativo") && ["finalizada","reabierto"].includes(record.estado),
    approve: supervisor && record.estado === "cerrado_operativo" && !!record.usuario_id && !!record.cerrado_por
      && actor!.id !== record.usuario_id && actor!.id !== record.cerrado_por,
    reopen: supervisor && ["cerrado_operativo","aprobado"].includes(record.estado),
  }
}

// Previous-cycle signatures are retained but cannot be presented as current after reopening.
export function currentSignature<T extends SignatureRecord>(records: readonly T[], record: TransitionRecord, type: "cierre_operativo" | "aprobacion_supervisor"): T | undefined {
  const valid = type === "cierre_operativo" ? ["cerrado_operativo","aprobado"].includes(record.estado) : record.estado === "aprobado"
  const actor = type === "cierre_operativo" ? record.cerrado_por : record.aprobado_por
  if (!valid || !actor) return undefined
  const reopen = record.reabierto_fecha ? Date.parse(record.reabierto_fecha) : -Infinity
  return records.filter(s => {
    const signed = Date.parse(s.firmado_en)
    return s.tipo_firma === type && s.usuario_id === actor && Number.isFinite(signed) && signed > reopen
  }).sort((a,b) => Date.parse(b.firmado_en) - Date.parse(a.firmado_en))[0]
}
