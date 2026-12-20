import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { NextRequest } from "next/server"
import { POST, GET } from "./route"
const project="https://activation-fixture.invalid"
const invitation={id:"10000000-0000-0000-0000-000000000001",email:"new@example.invalid",nombre:"Synthetic",rol:"operativo",grupo_id:"20000000-0000-0000-0000-000000000001",usado:false,expira_at:"2099-01-01T00:00:00Z"}
const userId="30000000-0000-0000-0000-000000000001"
let used=false, existing=false, profileFailure=false, expired=false, missing=false
const calls:{path:string,method:string,body:any}[]=[]
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json"}})
const req=(body:unknown={token:"synthetic-token",password:"synthetic-password"})=>new NextRequest("http://localhost/api/activar",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(body)})
beforeEach(()=>{
  used=false;existing=false;profileFailure=false;expired=false;missing=false;calls.length=0
  vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL",project)
  vi.stubEnv("SUPABASE_SERVICE_ROLE_KEY","synthetic-service")
  vi.stubGlobal("fetch",vi.fn(async(input:RequestInfo|URL,init?:RequestInit)=>{
    const url=new URL(typeof input==="string"||input instanceof URL?input:input.url)
    if(url.origin!==project) throw Error("External call")
    const method=init?.method??"GET",body=init?.body?JSON.parse(String(init.body)):null
    calls.push({path:url.pathname,method,body})
    if(url.pathname==="/rest/v1/invitaciones"&&method==="GET") return json(missing?[]:[{...invitation,usado:used,expira_at:expired?"2000-01-01T00:00:00Z":invitation.expira_at}])
    if(url.pathname==="/rest/v1/invitaciones"&&method==="PATCH"){
      expect(url.searchParams.get("usado")).toBe("eq.false")
      expect(url.searchParams.get("token")).toBe("eq.synthetic-token")
      expect(url.searchParams.get("expira_at")).toMatch(/^gt\./)
      expect(body).toEqual({usado:true})
      if(used||expired)return json([])
      used=true;return json([invitation])
    }
    if(url.pathname==="/auth/v1/admin/users"&&method==="POST"){
      if(existing)return json({message:"already registered",code:"email_exists"},422)
      return json({id:userId,email:invitation.email,aud:"authenticated",role:"authenticated",app_metadata:{},user_metadata:{},created_at:"2026-01-01T00:00:00Z"})
    }
    if(url.pathname==="/rest/v1/usuarios"&&method==="POST")return profileFailure?json({code:"23505",message:"fixture conflict"},409):new Response(null,{status:201})
    throw Error("Unexpected endpoint "+method+" "+url.pathname)
  }))
})
afterEach(()=>{vi.unstubAllGlobals();vi.unstubAllEnvs()})
describe("D002 invitation activation SDK transport",()=>{
  it("rejects invalid token and password without requests",async()=>{
    expect((await POST(req({token:{},password:"synthetic-password"}))).status).toBe(400)
    expect((await POST(req({token:"synthetic-token",password:"short"}))).status).toBe(400)
    expect(calls).toHaveLength(0)
  })
  it("rejects expired and missing invitations",async()=>{
    expired=true;expect((await POST(req())).status).toBe(410)
    expired=false;missing=true;expect((await POST(req())).status).toBe(404)
    expect(calls.every(c=>c.method==="GET")).toBe(true)
  })
  it("claims once and creates a new profile only",async()=>{
    expect((await POST(req())).status).toBe(200)
    expect(calls.map(c=>c.method)).toEqual(["GET","PATCH","POST","POST"])
    expect(calls[3].body).toMatchObject({id:userId,grupo_id:invitation.grupo_id,rol:"operativo"})
    expect((await POST(req())).status).toBe(410)
  })
  it("allows one of two concurrent claims only",async()=>{
    const responses=await Promise.all([POST(req()),POST(req())])
    expect(responses.map(r=>r.status).sort()).toEqual([200,410])
    expect(calls.filter(c=>c.path==="/auth/v1/admin/users")).toHaveLength(1)
  })
  it("does not modify existing accounts",async()=>{
    existing=true;expect((await POST(req())).status).toBe(409)
    expect(used).toBe(true)
    expect(calls.map(c=>c.method)).toEqual(["GET","PATCH","POST"])
  })
  it("fails closed on profile insertion failure",async()=>{
    profileFailure=true;expect((await POST(req())).status).toBe(500)
    expect((await POST(req())).status).toBe(410)
    expect(calls.filter(c=>c.path==="/rest/v1/usuarios")).toHaveLength(1)
  })
})
