import { describe, expect, it } from "vitest"
import { currentSignature, transitionPermissions, type TransitionActor, type TransitionRecord } from "./d002-transition-ui"

const actor = (id: string, rol: string): TransitionActor => ({id,rol,activo:true,primer_login:false})
const rec: TransitionRecord = { estado:"cerrado_operativo", usuario_id:"preparer", cerrado_por:"closer", aprobado_por:null, reabierto_fecha:null }

describe("D002: controls shown on the reconciliation detail", () => {
  it.each(["borrador","en_proceso","cerrado_operativo","aprobado"])("does not offer closure from %s",estado=>{
    expect(transitionPermissions(actor("closer","operativo"),{...rec,estado}).close).toBe(false)
  })
  it.each(["finalizada","reabierto"])("offers closure from %s",estado=>{
    expect(transitionPermissions(actor("closer","operativo"),{...rec,estado}).close).toBe(true)
  })
  it.each(["preparer","closer"])("does not offer self-approval to %s",id=>{
    expect(transitionPermissions(actor(id,"supervisor"),rec).approve).toBe(false)
  })
  it("requires known, distinct preparer and closer, with supervisor role",()=>{
    expect(transitionPermissions(actor("other","supervisor"),rec).approve).toBe(true)
    expect(transitionPermissions(actor("other","admin"),{...rec,usuario_id:null}).approve).toBe(false)
    expect(transitionPermissions(actor("other","operativo"),rec).approve).toBe(false)
  })
  it("only offers reopening to supervisor/admin of a closed or approved record",()=>{
    expect(transitionPermissions(actor("other","admin"),{...rec,estado:"aprobado"}).reopen).toBe(true)
    expect(transitionPermissions(actor("other","operativo"),rec).reopen).toBe(false)
    expect(transitionPermissions(actor("other","supervisor"),{...rec,estado:"reabierto"}).reopen).toBe(false)
  })
  it("hides actions for inactive, first-login or missing actor",()=>{
    for (const a of [null,{...actor("other","admin"),activo:false},{...actor("other","admin"),primer_login:true}])
      expect(transitionPermissions(a,rec)).toEqual({close:false,approve:false,reopen:false})
  })
  it("retains older signatures without presenting them as the current cycle",()=>{
    const old = {tipo_firma:"aprobacion_supervisor",usuario_id:"other",usuario_nombre:"Previous",firmado_en:"2026-12-01T12:00:00Z"}
    const sameCycle = {...old,usuario_nombre:"Current",firmado_en:"2026-12-10T12:00:00Z"}
    const reopened = {...rec,estado:"reabierto",reabierto_fecha:"2026-12-02T12:00:00Z",aprobado_por:null}
    expect(currentSignature([old,sameCycle],reopened,"aprobacion_supervisor")).toBeUndefined()
    const approved = {...reopened,estado:"aprobado",aprobado_por:"other"}
    expect(currentSignature([old],approved,"aprobacion_supervisor")).toBeUndefined()
    expect(currentSignature([old,sameCycle],approved,"aprobacion_supervisor")).toBe(sameCycle)
    expect(currentSignature([old,sameCycle],{...approved,aprobado_por:"different"},"aprobacion_supervisor")).toBeUndefined()
  })
})
