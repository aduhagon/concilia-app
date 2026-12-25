import { writeFileSync } from "node:fs"
// Run against the GitHub Actions disposable Postgres service and local Next build only.
// Chromium loads the real pages, Supabase SDK and Next handlers. This narrowly scoped HTTP
// adapter simulates Auth/PostgREST; privileged save and transition RPCs run the real SQL.
// No real accounts, production credentials, network endpoints, or persistent deployment.
import { createServer } from "node:http"
import { spawn, execFileSync } from "node:child_process"
import { mkdtempSync, readFileSync, existsSync, rmSync, readdirSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { createHash } from "node:crypto"
import assert from "node:assert/strict"
import WebSocket from "ws"
import * as XLSX from "xlsx"

const app = "http://127.0.0.1:3000", adapter = "http://127.0.0.1:54321"
const anon = "synthetic-browser-anon", service = "synthetic-browser-service"
assert.equal(process.env.NEXT_PUBLIC_SUPABASE_URL,adapter)
assert.equal(process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,anon)
assert.equal(process.env.SUPABASE_SERVICE_ROLE_KEY,service)
assert.equal(process.env.PGHOST,"127.0.0.1")
assert.equal(process.env.PGDATABASE,"d002_schema_integration")
const operator = "10000000-0000-0000-0000-000000000001"
const supervisor = "10000000-0000-0000-0000-000000000002"
const cp = "30000000-0000-0000-0000-000000000001"
const period = "60000000-0000-0000-0000-000000000001"
const password = "fixture-only-password"
const sleep = ms=>new Promise(r=>setTimeout(r,ms))
const sql = statement => execFileSync("psql",["-X","-q","-A","-t","-v","ON_ERROR_STOP=1"],{
  input:"\\set VERBOSITY verbose\nSET standard_conforming_strings=on;\n"+statement+";\n",encoding:"utf8",stdio:["pipe","pipe","pipe"]
}).trim()
assert.equal(sql("SELECT current_database()"),"d002_schema_integration")
assert.equal(sql("SELECT count(*) FROM conciliaciones"),"0")
const lit = str => "'"+String(str).replaceAll("'","''")+"'"
const obj = value=>lit(JSON.stringify(value))+"::jsonb"
const rows = query=>JSON.parse(sql("SELECT coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) FROM ("+query+") t"))
const read = (table, predicate="TRUE", suffix="")=>rows("SELECT * FROM public."+table+" WHERE "+predicate+" "+suffix)
const email = id=>id===operator?"fixture-1@example.invalid":"fixture-2@example.invalid"
const actor = id=>({id,email:email(id),aud:"authenticated",role:"authenticated",app_metadata:{},user_metadata:{},created_at:"2026-12-01T00:00:00Z"})
const enc = x=>Buffer.from(JSON.stringify(x)).toString("base64url")
const token = id=>enc({alg:"HS256",typ:"JWT"})+"."+enc({sub:id,role:"authenticated",aud:"authenticated",exp:Math.floor(Date.now()/1000)+3600,iat:Math.floor(Date.now()/1000)})+".synthetic"
const tokens=new Map()
const authCalls=[], writes=[]
let reconciliationId=null
let auditMode="error", auditRequests=0
const learningAudits=[],learningAttempts=[];let learningMode="error",learningRequests=0,learningFeedbackFailure=true
const auditFixture={id:1,usuario_email:email(supervisor),accion:"login",tabla_afectada:null,registro_id:null,valor_anterior:null,valor_nuevo:null,observacion:"Synthetic audit recovered",created_at:"2026-12-01T00:00:00Z"}
const clave={tipo:"visual",operaciones:[{op:"campo",valor:"comprobante"}]}
const plantilla={
  id:"80000000-0000-0000-0000-000000000001",contraparte_id:cp,
  mapeo_compania:{fecha:"fecha",tipo:"tipo",comprobante:"comprobante",importe_ars:"importe"},
  mapeo_contraparte:{fecha:"fecha",tipo:"tipo",comprobante:"comprobante",importe:"importe"},
  reglas_tipos:[{id:"factura",label:"Facturas",tipo_compania:["FAC"],tipo_contraparte:["FC"],metodo_match:"clave",clave_compania:clave,clave_contraparte:clave,ventana_dias:5,prioridad:1}],
  tipos_sin_contraparte_compania:[],tipos_sin_contraparte_externa:[],config:{tolerancia_importe:1,ventana_dias_default:5,moneda_separada:false},
}
const eq=(url,key)=>url.searchParams.get(key)?.startsWith("eq.")?url.searchParams.get(key).slice(3):null
const pred=(url,key)=>eq(url,key)?key+"="+lit(eq(url,key)):"TRUE"
const usersList=()=>read("usuarios").filter(x=>[operator,supervisor].includes(x.id)).map(x=>({...x,grupos_trabajo:{nombre:"Synthetic group"}}))
function tableRows(path,url,userId) {
  switch(path) {
    case "usuarios": return usersList().filter(u=>!eq(url,"id")||u.id===eq(url,"id"))
    case "contrapartes": return read("contrapartes")
    case "cuentas_proveedor": return rows("SELECT c.*,jsonb_build_object('nombre',s.nombre) sociedades FROM cuentas_proveedor c JOIN sociedades s ON s.id=c.sociedad_id")
    case "plantillas_proveedor": return [plantilla]
    case "periodos": return read("periodos",pred(url,"id")).filter(x=>x.id===period)
    case "conciliaciones": {
      const id=eq(url,"id")
      const previous=url.searchParams.get("id")?.startsWith("neq.")
      return rows("SELECT x.*,jsonb_build_object('nombre',p.nombre) contrapartes,jsonb_build_object('cuenta_interna',a.cuenta_interna,'sociedades',jsonb_build_object('nombre',s.nombre)) cuentas_proveedor FROM conciliaciones x JOIN contrapartes p ON p.id=x.contraparte_id JOIN cuentas_proveedor a ON a.id=x.cuenta_proveedor_id JOIN sociedades s ON s.id=a.sociedad_id WHERE "+(id?"x.id="+lit(id):previous?"FALSE":"TRUE"))
    }
    case "movimientos": return read("movimientos",pred(url,"conciliacion_id"),"ORDER BY fecha,id")
    case "conciliacion_historial": return rows("SELECT h.*,jsonb_build_object('nombre',u.nombre) usuarios FROM conciliacion_historial h LEFT JOIN usuarios u ON u.id=h.usuario_id WHERE "+(eq(url,"conciliacion_id")?"h.conciliacion_id="+lit(eq(url,"conciliacion_id")):"TRUE")+" ORDER BY created_at DESC")
    case "firmas_conciliacion": return read(path,pred(url,"conciliacion_id"),"ORDER BY firmado_en")
    case "matches_agrupados": return read(path,pred(url,"conciliacion_id"))
    case "grupos_config": return [{color_primario:"#1E3A5F",color_acento:"#2B5CE6",color_fondo:"#F2F0EB",tipografia:"Sora",logo_url:null,nombre_display:"Concilia fixture"}]
    case "reclamos": case "notificaciones": return []
    default: throw Error("Unsupported fixture table: "+path)
  }
}
function response(res,status,data,headers={}) {
  res.writeHead(status,{"Content-Type":"application/json",...headers})
  res.end(JSON.stringify(data))
}
const server=createServer(async(req,res)=>{
  res.setHeader("Access-Control-Allow-Origin",app)
  res.setHeader("Access-Control-Allow-Methods","GET,POST,HEAD,OPTIONS")
  res.setHeader("Access-Control-Allow-Headers",req.headers["access-control-request-headers"]??"authorization,apikey,content-type,x-client-info")
  res.setHeader("Access-Control-Expose-Headers","content-range,location")
  if(req.method==="OPTIONS"){res.writeHead(204);res.end();return}
  const url=new URL(req.url,adapter)
  let body=null
  try {
    for await(const chunk of req) body=(body??"")+chunk
    body=body?JSON.parse(body):{}
    const bearer=req.headers.authorization?.replace(/^Bearer /i,"")
    const id=tokens.get(bearer)
    if(url.pathname==="/auth/v1/token") {
      const uid=[operator,supervisor].find(u=>email(u)===body.email)
      authCalls.push({id:uid??null,success:Boolean(uid&&body.password===password)})
      if(!uid||body.password!==password)return response(res,400,{msg:"Invalid credentials",code:"invalid_credentials"})
      const t=token(uid);tokens.set(t,uid)
      return response(res,200,{access_token:t,token_type:"bearer",expires_in:3600,refresh_token:"synthetic-refresh-"+uid,user:actor(uid)})
    }
    if(url.pathname==="/auth/v1/user")return id?response(res,200,actor(id)):response(res,401,{msg:"Invalid session",code:"bad_jwt"})
    if(url.pathname==="/auth/v1/logout")return response(res,200,{})
    if(url.pathname.startsWith("/rest/v1/rpc/")){
      const rpc=url.pathname.split("/").at(-1)
      if(rpc==="d008_registrar_feedback"){
        assert.equal(bearer,service);assert.equal(req.headers.apikey,service);assert.equal(body.p_actor,operator);assert.equal(body.p_contraparte,cp);assert.equal(body.p_anio,2026);assert.equal(body.p_mes,11)
        assert.equal(body.p_causa,"posterior_contraparte");assert.ok(["aceptar","rechazar"].includes(body.p_decision));assert.equal(body.p_patron.moneda,"ARS")
        learningAttempts.push(body)
        if(learningFeedbackFailure)return response(res,503,{code:"XX000",message:"synthetic audit failure"})
        learningAudits.push(body);return response(res,200,body.p_evento)
      }
      if(rpc==="d008_votos_clasificacion"){
        assert.equal(bearer,service);assert.equal(req.headers.apikey,service);assert.equal(body.p_actor,operator);assert.equal(body.p_contraparte,cp);assert.equal(body.p_anio,2026);assert.equal(body.p_mes,11);learningRequests++
        if(learningMode==="error")return response(res,503,{code:"XX000",message:"synthetic unavailable"})
        return response(res,200,learningMode==="empty"?[]:[1,2,3].map(m=>({origen:"compania",tipo_original:"FAC",tipo_normalizado:"factura",moneda:"ARS",signo_ars:1,signo_usd:0,periodo:202600+m,causa:"posterior_contraparte"})))
      }
      if(rpc==="d002_guardar_conciliacion"||rpc==="d002_transicion_conciliacion"){
        if(bearer!==service||req.headers.apikey!==service)return response(res,403,{code:"42501",message:"fixture denies non-service RPC"})
        const args=rpc==="d002_guardar_conciliacion"
          ? [lit(body.p_id)+"::uuid",lit(body.p_actor)+"::uuid",obj(body.p_header),obj(body.p_archivos),obj(body.p_movimientos),obj(body.p_agrupaciones),obj(body.p_decisiones)]
          : [lit(body.p_id)+"::uuid",lit(body.p_actor)+"::uuid",lit(body.p_accion),lit(body.p_observacion)]
        let result
        try {result=sql("SET ROLE service_role; SELECT public."+rpc+"("+args.join(",")+")")}
        catch(e){const code=String(e.stderr).match(/ERROR:\s+([0-9A-Z]{5}):/)?.[1]??"XX000";console.error("Candidate RPC error",rpc,code);return response(res,code==="42501"?403:422,{code,message:"synthetic SQL denial"})}
        writes.push({rpc,actor:body.p_actor,id:body.p_id,accion:body.p_accion})
        if(rpc==="d002_guardar_conciliacion"){reconciliationId=result;return response(res,200,result)}
        return response(res,200,null)
      }
      if(!id)return response(res,401,{code:"42501",message:"session required"})
      if(["obtener_ultima_conciliacion_vigente","get_cuentas_operativo","get_cuentas_supervision"].includes(rpc))return response(res,200,[])
      if(["crear_notificaciones_cierre","crear_notificacion_aprobacion","crear_notificacion_reapertura"].includes(rpc))return response(res,200,null)
      throw Error("Unsupported fixture RPC "+rpc)
    }
    if(url.pathname.startsWith("/rest/v1/")&&(req.method==="GET"||req.method==="HEAD")){
      if(!id)return response(res,401,{code:"42501",message:"session required"})
      if(url.pathname==="/rest/v1/auditoria"){
        auditRequests++
        const mode=auditMode
        await sleep(800)
        if(mode==="error")return response(res,500,{code:"XX000",message:"synthetic audit failure"})
        return response(res,200,mode==="empty"?[]:[auditFixture])
      }
      const all=tableRows(url.pathname.split("/").at(-1),url,id)
      const offset=Number(url.searchParams.get("offset")??0),limit=Number(url.searchParams.get("limit")??all.length)
      const data=all.slice(offset,offset+limit)
      const single=req.headers.accept?.includes("application/vnd.pgrst.object+json")
      if(single&&data.length!==1)return response(res,406,{code:"PGRST116",message:"Expected one row",details:"Results contain "+data.length+" rows"})
      return response(res,200,single?data[0]:data,{"Content-Range":data.length?offset+"-"+(offset+data.length-1)+"/"+all.length:"*/"+all.length})
    }
    response(res,404,{message:"Unsupported fixture route"})
  }catch(e){console.error("Fixture transport error",String(e));response(res,500,{message:"fixture error"})}
})
const tmp=mkdtempSync(join(tmpdir(),"d002-browser-"))
let next,chrome,ws,inspectPage
let appLog="",chromeLog="",stage="startup"
const browserErrors=[]
async function waitFor(fn,label,ms=20000){
  const deadline=Date.now()+ms
  while(Date.now()<deadline){
    try{const v=await fn();if(v)return v}catch{}
    await sleep(100)
  }
  throw new Error("Timed out: "+label)
}
try {
  await new Promise((resolve,reject)=>{server.once("error",reject);server.listen(54321,"127.0.0.1",resolve)})
  next=spawn(process.execPath,["node_modules/next/dist/bin/next","start","-H","127.0.0.1","-p","3000"],{stdio:["ignore","pipe","pipe"]})
  for(const stream of [next.stdout,next.stderr])stream.on("data",d=>{appLog=(appLog+d.toString()).slice(-8000)})
  await waitFor(async()=>{const r=await fetch(app+"/login");return r.ok},"Next app ready",30000)
  const chromeBin=process.env.CHROME_BIN??["/usr/bin/google-chrome","/usr/bin/chromium","/usr/bin/chromium-browser"].find(existsSync)
  assert.ok(chromeBin,"Chromium/Chrome must be installed on CI runner")
  chrome=spawn(chromeBin,["--headless=new","--no-sandbox","--disable-dev-shm-usage","--disable-gpu","--no-first-run","--no-proxy-server","--no-default-browser-check","--disable-background-networking","--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1","--remote-debugging-port=0","--remote-debugging-address=127.0.0.1","--user-data-dir="+join(tmp,"chrome"),"about:blank"],{stdio:["ignore","pipe","pipe"]})
  chrome.stderr.on("data",d=>{chromeLog=(chromeLog+d.toString()).slice(-4000)})
  const portFile=join(tmp,"chrome","DevToolsActivePort")
  await waitFor(()=>existsSync(portFile),"Chrome devtools")
  const port=readFileSync(portFile,"utf8").split("\n")[0]
  const tabs=await (await fetch("http://127.0.0.1:"+port+"/json/list")).json()
  const tab=tabs.find(t=>t.type==="page")
  ws=new WebSocket(tab.webSocketDebuggerUrl)
  await new Promise((resolve,reject)=>{ws.once("open",resolve);ws.once("error",reject)})
  let seq=0
  const pending=new Map()
  ws.on("message",raw=>{
    const m=JSON.parse(raw)
    if(m.id&&pending.has(m.id)){const {resolve,reject}=pending.get(m.id);pending.delete(m.id);m.error?reject(Error(m.error.message)):resolve(m.result)}
    if(m.method==="Runtime.exceptionThrown")browserErrors.push(m.params.exceptionDetails?.text??"browser exception")
  })
  const cdp=(method,params={})=>new Promise((resolve,reject)=>{const id=++seq;pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}))})
  await cdp("Page.enable");await cdp("Runtime.enable");await cdp("DOM.enable");await cdp("Network.enable")
  const js=async expression=>{
    const r=await cdp("Runtime.evaluate",{expression,returnByValue:true,awaitPromise:true})
    if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description??r.exceptionDetails.text)
    return r.result.value
  }
  inspectPage=()=>js("location.pathname+' | '+document.body?.innerText.slice(0,1800)")
  const q=JSON.stringify
  const has=txt=>js("document.body?.innerText?.toLocaleLowerCase().includes("+q(txt.toLocaleLowerCase())+")")
  const waitText=txt=>waitFor(()=>has(txt),txt)
  const waitButton=(label,scope="document")=>waitFor(()=>js("Array.from("+scope+".querySelectorAll('button')).some(e=>e.innerText.trim()==="+q(label)+"&&!e.disabled)"),"button "+label)
  const click=async(label,scope="document")=>{await waitButton(label,scope);assert.equal(await js("(()=>{const a=Array.from("+scope+".querySelectorAll('button')).filter(e=>e.innerText.trim()==="+q(label)+"&&!e.disabled);if(!a.length)return false;(a.at(-1)).click();return true})()"),true)}
  const setInput=async(selector,value)=>{
    await waitFor(()=>js("!!document.querySelector("+q(selector)+")"),selector)
    await js("(()=>{const e=document.querySelector("+q(selector)+");const proto=e instanceof HTMLTextAreaElement?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(proto,'value').set.call(e,"+q(value)+");e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));return true})()")
  }
  const nav=async(path)=>{await cdp("Page.navigate",{url:app+path});await waitFor(()=>js("location.pathname==="+q(path)+" && document.readyState==='complete'"),path)}
  const login=async(id)=>{
    await cdp("Network.clearBrowserCookies")
    await cdp("Storage.clearDataForOrigin",{origin:app,storageTypes:"all"})
    await nav("/login")
    await setInput('input[type="email"]',email(id))
    await setInput('input[type="password"]',password)
    await click("Ingresar")
    await waitFor(()=>js("location.pathname==='/' && document.readyState==='complete'"),"login redirect")
  }

  stage="operator login and import"
  await login(operator)
  await js("localStorage.setItem('nueva-periodo','LEGACY FOREIGN DRAFT');localStorage.setItem('nueva-saldos','{}')")
  await nav("/nueva")
  await waitFor(()=>js("localStorage.getItem('nueva-periodo')===null && localStorage.getItem('nueva-saldos')===null"),"legacy drafts removed")
  assert.equal(await has("LEGACY FOREIGN DRAFT"),false)
  await waitFor(()=>js("Array.from(document.querySelectorAll('select option')).some(e=>e.value==="+q(cp)+")"),"supplier option")
  await js("(()=>{const e=Array.from(document.querySelectorAll('select')).find(s=>Array.from(s.options).some(o=>o.value==="+q(cp)+"));e.value="+q(cp)+";e.dispatchEvent(new Event('change',{bubbles:true}));return true})()")
  await waitText("Plantilla lista")
  await waitText("Período y saldos")
  await click("Texto libre")
  await setInput('input[placeholder="Ej: Mayo 2026, Q1 2026, etc."]',"Diciembre 2026")
  await waitText("Archivos del período")
  assert.equal(await js("Object.keys(localStorage).some(k=>k.startsWith('nueva-'))"),false,"financial draft must not persist locally")
  console.log("PASS: legacy browser drafts removed; current draft not persisted")
  for(const label of ["Saldo final Compañía ARS","Saldo final Contraparte ARS"]){
    await js("(()=>{const l=[...document.querySelectorAll('label')].find(e=>e.textContent.trim()==="+q(label)+");const e=l.parentElement.querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,'250');e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));return true})()")
  }
  const paths=[join(tmp,"synthetic-company.xlsx"),join(tmp,"synthetic-supplier.xlsx")]
  for(let i=0;i<2;i++){
    const book=XLSX.utils.book_new()
    const sheet=XLSX.utils.json_to_sheet([{fecha:"2026-12-10",tipo:i?"FC":"FAC",comprobante:"A-001",importe:100},{fecha:"2026-12-11",tipo:i?"FC":"FAC",comprobante:"A-002",importe:150}])
    XLSX.utils.book_append_sheet(book,sheet,"Synthetic")
    writeFileSync(paths[i], XLSX.write(book,{bookType:'xlsx',type:'buffer'}))
  }
  const root=(await cdp("DOM.getDocument")).root.nodeId
  const inputs=(await cdp("DOM.querySelectorAll",{nodeId:root,selector:"input[type=file]"})).nodeIds
  assert.equal(inputs.length,2)
  const uploadStart=performance.now()
  for(let i=0;i<2;i++)await cdp("DOM.setFileInputFiles",{nodeId:inputs[i],files:[paths[i]]})
  const executeStart=performance.now()
  await click("Ejecutar conciliación")
  await waitText("Papel de conciliación")
  const reviewReady=performance.now()
  stage="responsive reconciliation review"
  await waitText("Qué requiere tu atención")
  const measure=async(name)=>{
    for(const width of [390,768,1366,1920]){
      await cdp("Emulation.setDeviceMetricsOverride",{width,height:900,deviceScaleFactor:1,mobile:false})
      await sleep(150)
      const dims=await js("({viewport:innerWidth,document:document.documentElement.scrollWidth,body:document.body.scrollWidth})")
      console.log("D004 UX "+name+" width="+width+" viewport="+dims.viewport+" document="+dims.document+" body="+dims.body)
      assert.equal(dims.viewport,width)
      // Record overflow for remediation; do not declare visual acceptance from width alone.
    }
    await cdp("Emulation.clearDeviceMetricsOverride")
  }
  if(process.env.D007_PRODUCTIVITY==="1"){
    await waitText("Productividad de conciliación")
    for(const id of ["d007-proposals","d007-human-decisions","d007-review-time","d007-processing-time"]){
      assert.equal(await js("!!document.querySelector('[data-testid="+id+"]')"),true,id)
    }
    await js("Array.from(document.querySelectorAll('summary')).find(e=>e.textContent.includes('Simular valor de productividad')).click()")
    const scope='section[aria-label="Productividad de conciliación"] details input'
    for(const [i,v] of ["90","30","15","80"].entries()){
      await js("(()=>{const e=document.querySelectorAll("+q(scope)+")["+i+"];Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,"+q(v)+");e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));})()")
    }
    await waitText("USD 1200.00/mes")
    await waitText("66.7%")
    console.log("PASS: D007 productivity panel and economic scenario")
    // Exercise actual mounted listeners in disposable Chromium. Explicit focus
    // emulation makes headless focus deterministic; blur is dispatched as a fixture.
    stage="D007 review timer and reset"
    await cdp("Emulation.setFocusEmulationEnabled",{enabled:true})
    await waitFor(()=>js("document.hasFocus() && !document.hidden"),"focused visible review")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'Shift'}))")
    const activeMinutes=()=>js("Number(document.querySelector('[data-testid=d007-review-time]').textContent.match(/([0-9.]+) min/)[1])")
    await waitFor(async()=>await activeMinutes()>=0.1,"active review accumulates",12000)
    await js("window.dispatchEvent(new Event('blur'))")
    const paused=await activeMinutes()
    await sleep(6500)
    assert.equal(await activeMinutes(),paused,"blur must stop active review estimate")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'Shift'}))")
    await waitFor(async()=>await activeMinutes()>paused,"activity after blur resumes",12000)
    await click("Volver a ejecutar")
    await waitText("Papel de conciliación")
    await waitFor(async()=>await activeMinutes()===0,"new execution resets active review")
    assert.equal(await js("Array.from(document.querySelectorAll("+q(scope)+")).every(e=>e.value==='')"),true,"new execution resets economic inputs")
    assert.equal(await has("USD 1200.00/mes"),false)
    console.log("PASS: D007 mounted review timer accumulates, pauses on blur, resumes and resets with new execution")
    stage="D007 responsive productivity panel"
    for(const width of [390,768,1366,1920]){
      await cdp("Emulation.setDeviceMetricsOverride",{width,height:900,deviceScaleFactor:1,mobile:false})
      await sleep(150)
      await js("(()=>{const p=document.querySelector('section[aria-label=\"Productividad de conciliación\"]');p.querySelector('details').open=true})()")
      const geometry=await js("(()=>{const p=document.querySelector('section[aria-label=\"Productividad de conciliación\"]');const r=p.getBoundingClientRect();return {viewport:innerWidth,left:r.left,right:r.right,client:p.clientWidth,scroll:p.scrollWidth,inputs:[...p.querySelectorAll('input')].map(e=>{const b=e.getBoundingClientRect();return {left:b.left,right:b.right}})}})()")
      assert.equal(geometry.viewport,width)
      assert.ok(geometry.left>=-1 && geometry.right<=width+1 && geometry.scroll<=geometry.client+1,JSON.stringify(geometry))
      for(const input of geometry.inputs)assert.ok(input.left>=geometry.left-1 && input.right<=geometry.right+1,JSON.stringify(geometry))
      console.log("PASS: D007 panel geometry width="+width+" "+JSON.stringify(geometry))
    }
    await cdp("Emulation.clearDeviceMetricsOverride")
    await cdp("Emulation.setFocusEmulationEnabled",{enabled:false})

  }
  await measure("new-review")
  await click("Decisiones (2)")
  await waitText("Decisiones individuales del motor")
  await setInput('input[aria-label="Buscar decisiones"]',"A-001")
  await waitText("1 decisiones encontradas")
  await measure("decision-review")
  await click("Presentación")
  stage="save actual candidate"
  const saveStart=performance.now()
  await click("Guardar")
  await waitText("Conciliación guardada correctamente")
  const saveReady=performance.now()
  console.log(`D006 E2E rows=4 upload_dispatch_ms=${(executeStart-uploadStart).toFixed(2)} execute_to_review_ms=${(reviewReady-executeStart).toFixed(2)} save_to_confirmation_ms=${(saveReady-saveStart).toFixed(2)} active_segments_ms=${(reviewReady-uploadStart+saveReady-saveStart).toFixed(2)}`)
  assert.match(reconciliationId,/^[0-9a-f-]{36}$/)
  const id=reconciliationId
  const saved=read("conciliaciones","id="+lit(id))[0]
  assert.equal(saved.estado,"finalizada");assert.equal(saved.usuario_id,operator)
  assert.equal(saved.saldo_final_compania_ars,250);assert.equal(saved.saldo_final_contraparte_ars,250)
  const files=read("archivos_fuente","conciliacion_id="+lit(id));assert.equal(files.length,2)
  const hashes=new Map(paths.map(p=>[p.split("/").at(-1),createHash("sha256").update(readFileSync(p)).digest("hex")]))
  for(const f of files){assert.equal(f.hash_sha256,hashes.get(f.nombre_original));assert.equal(f.filas_procesadas,2)}
  assert.equal(read("movimientos","conciliacion_id="+lit(id)).length,4)
  assert.equal(read("motor_decisiones","conciliacion_id="+lit(id)).filter(d=>d.mov_compania_id&&d.mov_contraparte_id).length,2)
  console.log("BROWSER PASS: two real XLSX uploads, four movements, two decisions, source SHA-256 and atomic SQL save")

  stage="closure and incorrect password"
  await click("Ver detalle →")
  await waitText("Estado y firmas")
  await waitText("Próxima acción")
  await measure("saved-review")
  await click("Cerrar conciliación")
  await setInput('input[type="password"]',"incorrect-fixture-password")
  await click("Firmar y cerrar")
  await waitText("No se pudo validar tu identidad o contraseña")
  assert.equal(read("conciliaciones","id="+lit(id))[0].estado,"finalizada")
  assert.equal(writes.length,1)
  await setInput('input[type="password"]',password)
  await click("Firmar y cerrar")
  await waitFor(()=>read("conciliaciones","id="+lit(id))[0].estado==="cerrado_operativo","closed in DB")
  await waitText("Firmas registradas")
  assert.equal(await js("[...document.querySelectorAll('button')].some(e=>e.innerText.trim()==='Aprobar conciliación')"),false)
  assert.equal(read("firmas_conciliacion","conciliacion_id="+lit(id)).length,1)
  const closureNotifications=read("notificaciones","conciliacion_id="+lit(id))
  assert.equal(closureNotifications.length,1);assert.equal(closureNotifications[0].usuario_id,supervisor);assert.equal(closureNotifications[0].origen_id,operator)
  console.log("D005 PASS: closure notifies only eligible independent same-group supervisor")
  console.log("BROWSER PASS: bad password denied; correct operator closure; approval not offered to operator")

  stage="supervisor approval"
  await login(supervisor);await nav("/conciliaciones/"+id)
  await waitText("Estado y firmas")
  await click("Aprobar conciliación")
  await setInput('input[type="password"]',password)
  await click("Firmar y aprobar")
  await waitFor(()=>read("conciliaciones","id="+lit(id))[0].estado==="aprobado","approved in DB")
  await waitFor(()=>js("!document.querySelector('input[type=password]') && [...document.querySelectorAll('button')].some(e=>e.innerText.trim()==='Reabrir')"),"approval detail reloaded")
  const approval=read("firmas_conciliacion","conciliacion_id="+lit(id)+" AND tipo_firma='aprobacion_supervisor'")[0]
  assert.equal(approval.usuario_id,supervisor)
  assert.equal(approval.hash_contenido,sql("SELECT public.d002_evidence_hash("+lit(id)+"::uuid)"))
  console.log("BROWSER PASS: independent supervisor approval, persisted identity and current SQL digest")

  stage="controlled reopening"
  await click("Reabrir")
  await waitText("Causa de reapertura")
  await click("Archivo incorrecto")
  await setInput('input[type="password"]',password)
  await click("Reabrir","document.querySelector('.fixed.inset-0')")
  await waitFor(()=>read("conciliaciones","id="+lit(id))[0].estado==="reabierto","reopened in DB")
  await waitText("Histórica")
  const state=read("conciliaciones","id="+lit(id))[0]
  assert.equal(state.aprobado_por,null);assert.equal(state.cerrado_por,null);assert.equal(state.reabierto_por,supervisor)
  assert.equal(read("firmas_conciliacion","conciliacion_id="+lit(id)).length,2)
  assert.equal(read("firmas_conciliacion","conciliacion_id="+lit(id)+" AND tipo_firma='aprobacion_supervisor'")[0].hash_contenido,approval.hash_contenido)
  assert.equal(read("conciliacion_historial","conciliacion_id="+lit(id)).length,3)
  assert.equal(read("audit_log","entidad_id="+lit(id)).length,4)
  assert.equal(writes.length,4);assert.ok(authCalls.some(c=>!c.success))
  const notificationRows=read("notificaciones","conciliacion_id="+lit(id))
  assert.equal(notificationRows.length,3)
  assert.deepEqual(notificationRows.filter(n=>n.tipo!=="conciliacion_cerrada").map(n=>n.usuario_id),[operator,operator])
  assert.ok(notificationRows.filter(n=>n.tipo!=="conciliacion_cerrada").every(n=>n.origen_id===supervisor))
  console.log("D005 PASS: approval and reopening notify actual preparer; no cross-group or inactive recipients")
  console.log("BROWSER PASS: controlled reopening, previous signatures retained and displayed historical, audit and history persisted")
  stage="saved historical signature PDF export"
  await cdp("Page.setDownloadBehavior",{behavior:"allow",downloadPath:tmp})
  await click("Descargar PDF")
  const reportFile=await waitFor(()=>readdirSync(tmp).find(name=>name.endsWith(".pdf")),"saved summary PDF download")
  const pdf=readFileSync(join(tmp,reportFile))
  assert.equal(pdf.subarray(0,4).toString(),"%PDF")
  const content=pdf.toString("latin1")
  assert.ok(content.includes("REABIERTA"),"PDF reflects reopened state")
  assert.ok(content.includes("Residual por explicar"),"PDF includes residual disclosure")
  for(const f of read("firmas_conciliacion","conciliacion_id="+lit(id)))assert.ok(content.includes(f.hash_contenido),"PDF retains historical signature hash")
  assert.equal(writes.length,4,"PDF is read-only")
  console.log("D005 PASS: synthetic saved PDF download, reopened state, residual and historical hashes, no writes")

  stage="audit failure and retry"
  const exportDisabled=()=>js("[...document.querySelectorAll('button')].find(e=>e.innerText.trim()==='Exportar CSV')?.disabled===true")
  await nav("/auditoria")
  await waitText("Log de auditoría")
  await waitText("No se pudo consultar el log de auditoría")
  assert.equal(await exportDisabled(),true)
  assert.equal(await has("Sin registros en la consulta"),false)
  auditMode="empty"
  await click("Reintentar")
  await waitFor(exportDisabled,"audit export disabled during retry")
  await waitText("Sin registros en la consulta")
  await waitButton("Exportar CSV")
  assert.equal(await has("No se pudo consultar"),false)
  auditMode="error"
  await nav("/auditoria")
  await waitText("No se pudo consultar el log de auditoría")
  auditMode="data"
  await click("Reintentar")
  await waitText("Synthetic audit recovered")
  await waitButton("Exportar CSV")
  assert.equal(await has("No se pudo consultar"),false)
  assert.ok(auditRequests>=4)
  assert.equal(writes.length,4)
  console.log("D006 AUDIT PASS: failure distinct from empty, export blocked during error and retry, recovered data, no writes")


  if(process.env.GITHUB_REF==="refs/heads/draft/concilia-d008-learning"){
    stage="D008 supervised learning browser fixture"
    plantilla.mapeo_compania.moneda="moneda";plantilla.mapeo_contraparte.moneda="moneda"
    await login(operator)
    await nav("/nueva")
    await waitFor(()=>js("Array.from(document.querySelectorAll('select option')).some(e=>e.value==="+q(cp)+")"),"supplier option")
    await js("(()=>{const e=Array.from(document.querySelectorAll('select')).find(s=>Array.from(s.options).some(o=>o.value==="+q(cp)+"));e.value="+q(cp)+";e.dispatchEvent(new Event('change',{bubbles:true}));return true})()")
    await waitText("Plantilla lista")
    await click("Texto libre")
    await setInput('input[placeholder="Ej: Mayo 2026, Q1 2026, etc."]',"Noviembre 2026")
    await waitText("Archivos del período")
    for(const [label,value] of [["Saldo final Compañía ARS","250"],["Saldo final Contraparte ARS","50"]]){
      await js("(()=>{const l=[...document.querySelectorAll('label')].find(e=>e.textContent.trim()==="+q(label)+");const e=l.parentElement.querySelector('input');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,"+q(value)+");e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));return true})()")
    }
    const pendingFiles=[join(tmp,"pending-company.xlsx"),join(tmp,"pending-supplier.xlsx")]
    for(let i=0;i<2;i++){
      const book=XLSX.utils.book_new()
      XLSX.utils.book_append_sheet(book,XLSX.utils.json_to_sheet(i?[{fecha:"2026-12-10",tipo:"FC",comprobante:"B-001",importe:50,moneda:"ARS"}]:[{fecha:"2026-12-10",tipo:"FAC",comprobante:"A-010",importe:100,moneda:"ARS"},{fecha:"2026-12-11",tipo:"FAC",comprobante:"A-020",importe:150,moneda:"ARS"}]),"Synthetic")
      writeFileSync(pendingFiles[i],XLSX.write(book,{bookType:"xlsx",type:"buffer"}))
    }
    const d=(await cdp("DOM.getDocument")).root.nodeId
    const up=(await cdp("DOM.querySelectorAll",{nodeId:d,selector:"input[type=file]"})).nodeIds
    for(let i=0;i<2;i++)await cdp("DOM.setFileInputFiles",{nodeId:up[i],files:[pendingFiles[i]]})
    await click("Ejecutar conciliación")
    await waitText("Papel de conciliación")
    await click("Clasificar pendientes (3)")
    await waitText("Sugerencias de clasificación")
    const causes = await js("[...document.querySelectorAll('select')].filter(e=>[...e.options].some(o=>o.value==='arrastre')).map(e=>[...e.options].map(o=>o.value))")
    assert.equal(causes.filter(c=>c.includes("posterior_contraparte")&&c.includes("no_contraparte")&&!c.includes("posterior_msu")).length,2)
    assert.equal(causes.filter(c=>c.includes("posterior_msu")&&c.includes("pendiente_msu")&&!c.includes("posterior_contraparte")).length,1)
    assert.equal(learningRequests,0,"memory must be consulted explicitly")
    await click("Consultar memoria aprobada")
    await waitText("Memoria no disponible")
    learningMode="empty";await click("Consultar memoria aprobada")
    await waitText("No hay sugerencias con evidencia suficiente")
    await waitText("0 períodos con evidencia")
    learningMode="votes";await click("Consultar memoria aprobada")
    await waitText("3 períodos aprobados coinciden")
    await waitText("1 aptos")
    const suggestions=()=>js("[...document.querySelectorAll('section[aria-label=\"Sugerencias aprendidas\"] button')].filter(b=>b.textContent==='Aceptar causa').length")
    assert.equal(await suggestions(),2)
    await click("Aceptar causa")
    await waitText("No se confirmó la auditoría")
    assert.equal(await suggestions(),2,"failure must retain both suggestions")
    assert.equal(await js("[...document.querySelectorAll('select')].filter(e=>e.value==='posterior_contraparte').length"),0,"failed audit must not apply cause")
    learningFeedbackFailure=false
    await click("Aceptar causa")
    await waitFor(async()=>await suggestions()===1,"accept removes one suggestion")
    assert.equal(await js("[...document.querySelectorAll('select')].filter(e=>e.value==='posterior_contraparte').length"),1,"accepted cause reaches manual classification")
    await click("Rechazar")
    await waitFor(async()=>await suggestions()===0,"reject removes remaining suggestion")
    assert.equal(await js("[...document.querySelectorAll('select')].filter(e=>e.value==='posterior_contraparte').length"),1,"rejection must not classify another movement")
    await waitFor(()=>learningAudits.length===2,"both feedback audit requests")
    assert.deepEqual(learningAudits.map(a=>a.p_decision).sort(),["aceptar","rechazar"])
    assert.equal(learningAttempts[0].p_evento,learningAttempts[1].p_evento,"retry uses same event ID")
    const validToken=[...tokens.entries()].filter(([,u])=>u===operator).at(-1)[0]
    const postLearning=async(token,body)=>fetch(app+"/api/aprendizaje",{method:"POST",headers:{"content-type":"application/json",...(token?{authorization:"Bearer "+token}:{})},body:JSON.stringify(body)})
    const body={cuenta:"50000000-0000-0000-0000-000000000001",contraparte:cp,anio:2026,mes:11,actor:supervisor,p_actor:supervisor}
    assert.equal((await postLearning(null,body)).status,401)
    assert.equal((await postLearning("invalid",body)).status,401)
    assert.equal((await postLearning(validToken,{...body,mes:13})).status,400)
    const secureResponse=await postLearning(validToken,body)
    assert.equal(secureResponse.status,200);assert.equal(secureResponse.headers.get("cache-control"),"no-store")
    assert.equal((await secureResponse.json()).votos.length,3)
    assert.equal(writes.length,4,"learning did not write reconciliation or approve")
    console.log("D008.1 BROWSER PASS: maturity, server feedback failure leaves draft unchanged, stable retry ID, acceptance/rejection and no reconciliation writes (synthetic RPC projection)")
  }

} catch(e) {
  console.error("Browser smoke failed at",stage,e.message, "browser errors:",browserErrors.slice(-8))
  if(inspectPage) { try{console.error("Synthetic page:",await inspectPage())}catch{} }
  console.error("Next output:",appLog.slice(-5000));console.error("Chrome output:",chromeLog.slice(-1000))
  process.exitCode=1
} finally {
  if(ws)ws.close()
  if(chrome)chrome.kill()
  if(next)next.kill()
  server.closeAllConnections()
  await new Promise(resolve=>server.close(resolve))
  await sleep(200)
  try{rmSync(tmp,{recursive:true,force:true})}catch{}
}
