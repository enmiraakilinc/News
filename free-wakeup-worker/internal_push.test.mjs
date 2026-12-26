// Eski hatırlatma isteğini VPS adresine iletir.
import test from 'node:test';
import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {internalPush} from './internal_push.mjs';
const secret='isolated-test-only-'.repeat(3);
const body={id:'00000000-0000-4000-8000-000000000001',message:{token:'fictional-device-token-only',data:{type:'wake',eventId:'test'},android:{priority:'HIGH',ttl:'60s',collapse_key:'wake'}}};
function request(value=body,{age=0,tamper=false}={}){
 const time=String(Date.now()-age),raw=JSON.stringify(value),signature=createHmac('sha256',secret).update(time+'\n'+raw).digest('hex');
 return new Request('https://worker/internal/push',{method:'POST',headers:{'x-neural-time':time,'x-neural-signature':tamper?'0'.repeat(64):signature},body:raw});
}
test('signed transport rejects tampering, stale requests, arbitrary notifications and replay',async()=>{
 let forwarded=0,used=false;
 const env={NEURAL_PUSH_SECRET:secret,FIREBASE_PROJECT_ID:'test',WAKE_RATE:{idFromName:n=>n,get:()=>({fetch:async()=>{const status=used?429:200;used=true;return new Response('',{status});}})}};
 const deps={token:async()=>'test-only',fetch:async()=>{forwarded++;return new Response('',{status:200});}};
 for(const input of [request(body,{tamper:true}),request(body,{age:120000})])assert.equal((await internalPush(input,env,deps)).status,401);
 assert.equal((await internalPush(request({...body,message:{...body.message,notification:{title:'not allowed'}}}),env,deps)).status,400);
 assert.equal(forwarded,0);
 assert.equal((await internalPush(request(),env,deps)).status,200);
 assert.equal((await internalPush(request(),env,deps)).status,409);
 assert.equal(forwarded,1);
});

test('signed transport forwards generic high-priority chat events',async()=>{
 let forwarded;
 const env={NEURAL_PUSH_SECRET:secret,FIREBASE_PROJECT_ID:'test',WAKE_RATE:{idFromName:n=>n,get:()=>({fetch:async()=>new Response('',{status:200})})}};
 const result=await internalPush(request({...body,message:{...body.message,data:{
  type:'chat',recipientUid:'recipient',chatId:'direct',messageId:'message',eventId:'request_message',
 }}}),env,{token:async()=>'test-only',fetch:async(_url,options)=>{
  forwarded=JSON.parse(options.body).message;
  return new Response('',{status:200});
 }});
 assert.equal(result.status,200);
 assert.deepEqual(forwarded.data,{
  type:'chat',recipientUid:'recipient',chatId:'direct',messageId:'message',eventId:'request_message',
 });
 assert.equal(forwarded.android.priority,'HIGH');
});

test('signed transport forwards heart and turn events',async()=>{
 const env={NEURAL_PUSH_SECRET:secret,FIREBASE_PROJECT_ID:'test',WAKE_RATE:{idFromName:n=>n,get:()=>({fetch:async()=>new Response('',{status:200})})}};
 for(const type of ['heart','turn']){
  const value={...body,message:{token:body.message.token,data:{type,recipientUid:'r',eventId:'e'},android:{priority:'HIGH',ttl:'3600s'}}};
  assert.equal((await internalPush(request(value),env,{token:async()=>'test-only',fetch:async()=>new Response('',{status:200})})).status,200);
 }
});

test('signed transport accepts one-hour chat ttl and rejects longer ttl',async()=>{
 let forwarded=0;
 const env={NEURAL_PUSH_SECRET:secret,FIREBASE_PROJECT_ID:'test',WAKE_RATE:{idFromName:n=>n,get:()=>({fetch:async()=>new Response('',{status:200})})}};
 const deps={token:async()=>'test-only',fetch:async()=>{forwarded++;return new Response('',{status:200});}};
 const withTtl=(ttl,id)=>({...body,id,message:{...body.message,data:{type:'chat',chatId:'c'},android:{priority:'HIGH',ttl}}});
 assert.equal((await internalPush(request(withTtl('3600s','00000000-0000-4000-8000-000000000002')),env,deps)).status,200);
 assert.equal((await internalPush(request(withTtl('7200s','00000000-0000-4000-8000-000000000003')),env,deps)).status,400);
 assert.equal(forwarded,1);
});

test('signed transport reports unregistered devices as 410 so the server can drop the token',async()=>{
 const env={NEURAL_PUSH_SECRET:secret,FIREBASE_PROJECT_ID:'test',WAKE_RATE:{idFromName:n=>n,get:()=>({fetch:async()=>new Response('',{status:200})})}};
 const fcmError={error:{status:'NOT_FOUND',details:[{'@type':'type.googleapis.com/google.firebase.fcm.v1.FcmError',errorCode:'UNREGISTERED'}]}};
 const result=await internalPush(request(),env,{token:async()=>'test-only',fetch:async()=>Response.json(fcmError,{status:404})});
 assert.equal(result.status,410);
 assert.equal((await result.json()).error.code,'fcm_device_unregistered');
});
