import test from 'node:test';
import assert from 'node:assert/strict';
import {turnServers,turnUsage} from '../src/turn.mjs';

test('without a key no request is made',async()=>{
 assert.deepEqual(await turnServers({},()=>assert.fail('called')),{iceServers:[]});
});

test('only the short-lived credentials are returned; errors give an empty list',async()=>{
 const env={TURN_KEY_ID:'kimlik',TURN_KEY_API_TOKEN:'gizli'};
 const servers=[{urls:['turn:turn.cloudflare.com:3478'],username:'u',credential:'c'}];
 const result=await turnServers(env,async(url,options)=>{
  assert.equal(options.headers.Authorization,'Bearer gizli');
  return {ok:true,json:async()=>({iceServers:servers})};
 });
 assert.deepEqual(result,{iceServers:servers});
 assert.deepEqual(await turnServers(env,async()=>({ok:false,status:403})),{iceServers:[]});
});

test('monthly TURN usage is read from the first of the month and warns near the free limit',async()=>{
 const env={CLOUDFLARE_ACCOUNT_ID:'a'.repeat(32),CLOUDFLARE_ANALYTICS_TOKEN:'t'};
 let query;
 const reply=groups=>async(url,options)=>{query=JSON.parse(options.body).query;
  return {ok:true,status:200,json:async()=>({data:{viewer:{accounts:[{callsTurnUsageAdaptiveGroups:groups}]}}})};};
 const usage=await turnUsage(env,reply([{sum:{egressBytes:9e11}}]),new Date('2026-12-25T10:00:00Z'));
 assert.deepEqual(usage,{bytes:9e11,limitBytes:1e12,warning:true});
 assert.match(query,/date_geq:"2026-12-01",date_leq:"2026-12-25"/);
 assert.equal((await turnUsage(env,reply([]))).bytes,0);
 assert.equal(await turnUsage({},reply([])),null);
 assert.equal(await turnUsage(env,async()=>({ok:false,status:403,json:async()=>({data:null})})),null);
});
