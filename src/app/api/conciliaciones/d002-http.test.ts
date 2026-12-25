import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { NextRequest } from "next/server"
import { POST as save } from "./guardar/route"
import { POST as transition } from "./transicion/route"

// Actual supabase-js client and Next route handlers, with an isolated in-memory HTTP transport.
// No credentials, network requests, or live database. SQL authorization is tested separately.
const project = "https://d002-fixture.invalid"
const anon = "synthetic-anon-key"
const service = "synthetic-service-key"
const actor = "10000000-0000-0000-0000-000000000001"
const other = "10000000-0000-0000-0000-000000000002"
const reconciliation = "70000000-0000-0000-0000-000000000001"
const password = "synthetic-only-password"
const user = (id: string) => ({id,aud:"authenticated",role:"authenticated",email:"fixture@example.invalid",
  app_metadata:{},user_metadata:{rol:"admin",actor:other},created_at:"2026-12-01T00:00:00Z"})
function jwt(id: string) {
  const enc = (v: unknown) => Buffer.from(JSON.stringify(v)).toString("base64url")
  return enc({alg:"HS256",typ:"JWT"})+"."+enc({sub:id,role:"authenticated",exp:Math.floor(Date.now()/1000)+3600})+".synthetic"
}
const token = jwt(actor)
const calls: { path:string; authorization:string|null; apikey:string|null; body:any }[] = []
let invalidSession = false
let invalidPassword = false
let passwordActor = actor
let rpcError: string | null = null
let saveResult: string | null = reconciliation
const json = (body: unknown, status=200) => new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json"}})
beforeEach(()=>{
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL",project)
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY",anon)
  vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY",service)
  calls.length=0; invalidSession=false; invalidPassword=false; passwordActor=actor; rpcError=null; saveResult=reconciliation
  vi.stubGlobal("fetch",vi.fn(async (input: RequestInfo | URL, init?: RequestInit)=>{
    const url = new URL(typeof input==="string" || input instanceof URL ? input : input.url)
    if (url.origin!==project) throw new Error("Unexpected external request")
    const path = url.pathname
    const h = new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined))
    const body = init?.body ? JSON.parse(String(init.body)) : null
    calls.push({path,authorization:h.get("authorization"),apikey:h.get("apikey"),body})
    if (path==="/auth/v1/user") return invalidSession ? json({msg:"invalid token",code:"bad_jwt"},401) : json(user(actor))
    if (path==="/auth/v1/token") {
      return invalidPassword ? json({msg:"Invalid credentials",code:"invalid_credentials"},400) :
        json({access_token:jwt(passwordActor),token_type:"bearer",expires_in:3600,refresh_token:"synthetic-refresh",user:user(passwordActor)})
    }
    if (path.startsWith("/rest/v1/rpc/")) {
      if (rpcError) return json({code:rpcError,message:"synthetic denial",details:null,hint:null},rpcError==="42501"?403:409)
      return json(path.endsWith("/d002_guardar_conciliacion") ? saveResult : null)
    }
    throw new Error("Unexpected endpoint: "+path)
  }))
})
afterEach(()=>{vi.unstubAllGlobals();vi.unstubAllEnvs()})
const saveBody = {id:reconciliation,actor:other,p_actor:other,header:{estado:"aprobado",usuario_id:other},archivos:[],movimientos:[],agrupaciones:[],decisiones:[]}
const transitionBody = {id:reconciliation,accion:"aprobado",password,observacion:"synthetic approval",p_actor:other,password_verified:true}
const req = (path: string,body: unknown,bearer: string|null=token) => new NextRequest("http://localhost/api/conciliaciones/"+path,{
  method:"POST",headers:{"Content-Type":"application/json",...(bearer?{Authorization:"Bearer "+bearer}:{})},body:JSON.stringify(body)
})
const rpc = () => calls.filter(c=>c.path.startsWith("/rest/v1/rpc/"))
describe("D002 actual SDK transport and route authorization",()=>{
  it("does not call Supabase when bearer is absent",async()=>{
    expect((await save(req("guardar",saveBody,null))).status).toBe(401)
    expect((await transition(req("transicion",transitionBody,null))).status).toBe(401)
    expect(calls).toHaveLength(0)
  })
  it("does not reach privileged RPC after invalid session",async()=>{
    invalidSession=true
    expect((await save(req("guardar",saveBody))).status).toBe(401)
    expect((await transition(req("transicion",transitionBody))).status).toBe(401)
    expect(rpc()).toHaveLength(0)
  })
  it("derives save actor from verified session, not body or metadata",async()=>{
    const res=await save(req("guardar",saveBody))
    expect(res.status).toBe(201); expect(await res.json()).toEqual({ok:true,id:reconciliation})
    expect(calls[0]).toMatchObject({path:"/auth/v1/user",authorization:"Bearer "+token,apikey:anon})
    expect(rpc()).toHaveLength(1)
    expect(rpc()[0]).toMatchObject({path:"/rest/v1/rpc/d002_guardar_conciliacion",authorization:"Bearer "+service,apikey:service,body:{p_actor:actor,p_id:reconciliation}})
    expect(rpc()[0].body.actor).toBeUndefined()
  })
  it.each([["compania","posterior_msu"],["contraparte","posterior_contraparte"],["compania","pendiente_msu"],["contraparte","no_contraparte"]])("blocks invalid new pairing %s / %s before RPC",async(origen,estado_conciliacion)=>{
    expect((await save(req("guardar",{...saveBody,movimientos:[{origen,estado_conciliacion}]}))).status).toBe(422)
    expect(rpc()).toHaveLength(0)
  })
  it("passes both corrected origin/cause pairs to the verified save RPC",async()=>{
    const movimientos=[{origen:"compania",estado_conciliacion:"posterior_contraparte"},{origen:"contraparte",estado_conciliacion:"posterior_msu"}]
    expect((await save(req("guardar",{...saveBody,movimientos}))).status).toBe(201)
    expect(rpc()[0].body.p_movimientos).toEqual(movimientos)
  })
  it.each([["42501",403],["23505",409]])("does not acknowledge DB rejection %s",async(code,status)=>{
    rpcError=String(code)
    const res=await save(req("guardar",saveBody))
    expect(res.status).toBe(status); expect((await res.json()).ok).toBeUndefined()
  })
  it("does not acknowledge an unexpected saved ID",async()=>{
    saveResult=other
    expect((await save(req("guardar",saveBody))).status).toBe(502)
  })
  it("rejects invalid password and never calls service RPC",async()=>{
    invalidPassword=true
    const res=await transition(req("transicion",transitionBody))
    expect(res.status).toBe(403);expect((await res.json()).code).toBe("CREDENTIALS")
    expect(rpc()).toHaveLength(0)
  })
  it("rejects a reauthentication response for a different user",async()=>{
    passwordActor=other
    expect((await transition(req("transicion",transitionBody))).status).toBe(403)
    expect(rpc()).toHaveLength(0)
  })
  it.each(["cerrado_operativo","aprobado","reabierto"])("reauthenticates before %s and sends no password to the database",async accion=>{
    const res=await transition(req("transicion",{...transitionBody,accion}))
    expect(res.status).toBe(200);expect(await res.json()).toEqual({ok:true})
    expect(calls.map(c=>c.path)).toEqual(["/auth/v1/user","/auth/v1/token","/rest/v1/rpc/d002_transicion_conciliacion"])
    expect(calls[1].body).toMatchObject({email:"fixture@example.invalid",password})
    expect(rpc()[0]).toMatchObject({apikey:service,authorization:"Bearer "+service})
    expect(rpc()[0].body).toEqual({p_id:reconciliation,p_actor:actor,p_accion:accion,p_observacion:"synthetic approval"})
  })
  it("surfaces database authorization denial without exposing database message",async()=>{
    rpcError="42501"
    const res=await transition(req("transicion",transitionBody))
    expect(res.status).toBe(403)
    expect(await res.json()).toEqual({error:"No se pudo completar la transición"})
  })
  it("rejects invalid transition without making external calls",async()=>{
    expect((await transition(req("transicion",{...transitionBody,accion:"arbitrary"}))).status).toBe(400)
    expect(calls).toHaveLength(0)
  })
})
