// Panelden güncelleme mesajı: alıcılar, parola, yinelenmeme, yazma kuralı ve sürüm notları.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {mkdtemp,writeFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {listRecipients,sendAdminMessage,messageCommit} from '../src/admin_message.mjs';
import {validateCommitRequest} from '../src/commit.mjs';
import {applyWrite} from '../src/write_codec.mjs';
import {authorizeWrite,Instant} from '../src/write_policy.mjs';
import {releaseNotes} from '../src/updates.mjs';

const admin='admin1',batchId='11111111-2222-4333-8444-555555555555';
const chat=(members,group=false)=>({group:{booleanValue:group},members:{arrayValue:{values:members.map(stringValue=>({stringValue}))}},
 names:{mapValue:{fields:{u2:{stringValue:'Deniz'}}}}});
const rows=[{id:'direct_admin1_u2',chat:chat([admin,'u2']),contact:null},
 {id:'group1',chat:chat([admin,'u2','u3'],true),contact:null},
 {id:'hidden1',chat:chat([admin,'u4']),contact:{hidden:{booleanValue:true}}}];
const pool={
 connect:async()=>({query:async sql=>({rows:sql.startsWith('SELECT c.')?rows:[]}),release(){}}),
 query:async()=>({rows:[{deleted:false,banned:false}]}),
};

function setup({password='dogru',allowed=true}={}){
 const written=new Set(),notified=[];
 const deps={pool,adminUid:admin,apiKey:'k',
  services:{store:{reserve:async()=>allowed},notifyChatMessages:async paths=>{notified.push(...paths);}},
  authAdmin:{getUser:async()=>({email:'a@accounts.neural.invalid'})},
  fetcher:async(url,options)=>JSON.parse(options.body).password===password
   ?{ok:true,json:async()=>({localId:admin})}:{ok:false,json:async()=>({error:{message:'INVALID_LOGIN_CREDENTIALS'}})},
  write:async(_pool,body)=>{
   const fresh=!written.has(body.requestId);written.add(body.requestId);
   return {requestId:body.requestId,createdMessages:fresh?[body.operations[0].path]:[]};
  }};
 return {deps,written,notified};
}
const request={batchId,chatIds:['direct_admin1_u2'],text:'Yeni sürüm',password:'dogru'};

test('only visible direct chats of the admin are recipients',async()=>{
 assert.deepEqual(await listRecipients(pool,admin),[{chatId:'direct_admin1_u2',uid:'u2',name:'Deniz'}]);
});

test('same request is written and notified once',async()=>{
 const {deps,written,notified}=setup();
 assert.equal((await sendAdminMessage(request,deps)).results[0].status,'sent');
 assert.equal((await sendAdminMessage(request,deps)).results[0].status,'duplicate');
 assert.equal(written.size,1);assert.equal(notified.length,1);
});

test('wrong password, rate limit and unknown recipient write nothing',async()=>{
 for(const [body,options,status] of [
  [{...request,password:'yanlis'},{},403],
  [request,{allowed:false},429],
  [{...request,chatIds:['group1']},{},400],
  [{...request,chatIds:['hidden1']},{},400],
  [{...request,text:'  '},{},400],
 ]){
  const {deps,written}=setup(options);
  await assert.rejects(sendAdminMessage(body,deps),error=>error.status===status);
  assert.equal(written.size,0);
 }
});

test('message has the app shape and passes the normal write rules',async()=>{
 const body=validateCommitRequest(messageCommit(batchId,'direct_admin1_u2','Merhaba',admin));
 const now=Instant.parse('2026-12-26T10:00:00Z');
 const old={group:false,members:[admin,'u2'],updatedAt:Instant.parse('2026-12-25T10:00:00Z')};
 const docs={'chats/direct_admin1_u2':old};
 const read=async p=>docs[p]??null;
 for(const op of body.operations){
  const before=await read(op.path),after=applyWrite(before,op,now);
  assert.equal(await authorizeWrite({path:op.path,before,after,uid:admin,now,read}),true);
  if(op.type==='set')assert.deepEqual(Object.keys(after).sort(),['openAt','readBy','replyTo','scheduled','sender','sentAt','text']);
 }
});

test('release notes fill empty catalog entries from the version file',async()=>{
 const dir=await mkdtemp(path.join(tmpdir(),'notes-'));
 try{
  const item=(name,code,notes)=>({name,code,sha256:'a'.repeat(64),notes});
  await writeFile(path.join(dir,'catalog.json'),JSON.stringify([item('1.0.0',1,'Eski'),item('1.0.1',2,'')]));
  await writeFile(path.join(dir,'1.0.1.json'),JSON.stringify(item('1.0.1',2,'Düzeltme\nBuild code: 2')));
  assert.deepEqual(await releaseNotes({get:async()=>null},dir),
   [{name:'1.0.1',code:2,notes:'Düzeltme'},{name:'1.0.0',code:1,notes:'Eski'}]);
 }finally{await rm(dir,{recursive:true,force:true});}
});

test('panel merges notes and sends only from the confirmation button',()=>{
 const js=readFileSync(new URL('../../admin-panel/panel.js',import.meta.url),'utf8');
 const mergeNotes=new Function(js.match(/function mergeNotes[\s\S]*?\n}/)[0]+';return mergeNotes;')();
 assert.equal(mergeNotes([{name:'1.0.1',notes:'B'}]),'B');
 assert.equal(mergeNotes([{name:'1.0.1',notes:'B'},{name:'1.0.0',notes:'A'}]),'Sürüm 1.0.1\nB\n\nSürüm 1.0.0\nA');
 assert.equal(js.split('/admin/api/message/send').length,2);
 assert.match(js,/\$\('#message-send'\)\.addEventListener\('click'/);
});
