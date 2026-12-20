import assert from 'node:assert/strict'
import {createClient} from '@supabase/supabase-js'
const url=process.env.API_URL, anon=process.env.ANON_KEY, service=process.env.SERVICE_ROLE_KEY
assert.equal(new URL(url).hostname,'127.0.0.1')
assert.equal(new URL(url).port,'54321')
assert.ok(anon && service)
const client=key=>createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}})
const admin=client(service), password='D002-synthetic-only-2026!'
const groupA='10000000-0000-0000-0000-000000000001',groupB='10000000-0000-0000-0000-000000000002'
const actors=[]
for(const [i,role,group,active] of [[1,'operativo',groupA,true],[2,'admin',groupA,true],[3,'operativo',groupB,true],[4,'operativo',groupA,false]]){
 const email='fixture-'+i+'@example.com'
 const {data,error}=await admin.auth.admin.createUser({email,password,email_confirm:true})
 assert.ifError(error);const id=data.user.id
 const inserted=await admin.from('usuarios').insert({id,grupo_id:group,rol:role,activo:active});assert.ifError(inserted.error)
 const c=client(anon);const sign=await c.auth.signInWithPassword({email,password});assert.ifError(sign.error);assert.equal(sign.data.user.id,id)
 actors.push({id,c,email})
}
const [op,ad,other,inactive]=actors
const wrong=await client(anon).auth.signInWithPassword({email:op.email,password:'incorrect-password'})
assert.ok(wrong.error)
const own=await op.c.from('usuarios').select('id');assert.ifError(own.error);assert.equal(own.data.length,3);assert.ok(!own.data.some(x=>x.id===other.id))
const deny=await op.c.from('usuarios').update({rol:'admin'}).eq('id',op.id).select('id')
assert.ok(deny.error||deny.data.length===0)
const forged=await op.c.from('audit_log').insert({usuario_id:ad.id,grupo_id:groupA});assert.ok(forged.error)
const valid=await op.c.from('audit_log').insert({usuario_id:op.id,grupo_id:groupA});assert.ifError(valid.error)
const disabled=await inactive.c.from('usuarios').select('id');assert.ifError(disabled.error);assert.equal(disabled.data.length,0)
const cross=await ad.c.from('usuarios').update({rol:'supervisor'}).eq('id',other.id).select('id')
assert.ok(cross.error||cross.data.length===0)
const allowed=await ad.c.from('usuarios').update({rol:'supervisor'}).eq('id',op.id).select('id');assert.ifError(allowed.error);assert.equal(allowed.data.length,1)
const final=await admin.from('usuarios').select('id,rol');assert.ifError(final.error)
assert.equal(final.data.find(x=>x.id===op.id).rol,'supervisor');assert.equal(final.data.find(x=>x.id===other.id).rol,'operativo')
console.log('LIVE AUTH PASS: real password authentication, JWT identity, RLS group isolation, inactive user, escalation denial and audit actor integrity')
