// Yonetim paneli hesap listesinin otomatik sinamasidir.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {listAccounts,listPasswordResetLogs,completePasswordReset,finishPasswordReset,rejectPasswordReset,deletePasswordReset,accountAccess,listBans,banAccount,unbanAccount,resetBanSchemaForTest} from '../src/admin_accounts.mjs';

test('account list reads through the privileged list function',async()=>{
 const queries=[];
 const pool={async query(sql){queries.push(sql);return{rows:[
  {uid:'u1',username:'melekim',display_name:'Melek',email:null,online:true,last_seen_at:'2026-12-07T10:00:00Z',activity:'Giriste'},
  {uid:'u2',username:null,display_name:'Ahmet',email:'a@b.co',online:false,last_seen_at:null,activity:null},
 ]};}};
 const result=await listAccounts(pool);
 assert.equal(queries.length,1);
 assert.match(queries[0],/neural\.admin_list_accounts\(\)/);
 assert.deepEqual(result.rows.map(r=>[r.uid,r.username,r.displayName,r.status]),[
  ['u1','melekim','Melek','Çevrimiçi'],['u2',null,'Ahmet','Çevrimdışı']]);
});

test('list function bypasses row security only for the API role',()=>{
 const sql=readFileSync(new URL('../sql/015_admin_account_list.sql',import.meta.url),'utf8');
 assert.match(sql,/SECURITY DEFINER/);
 assert.match(sql,/SET search_path=''/);
 assert.match(sql,/REVOKE ALL ON FUNCTION neural\.admin_list_accounts\(\) FROM PUBLIC/);
 assert.match(sql,/GRANT EXECUTE ON FUNCTION neural\.admin_list_accounts\(\) TO neural_api/);
 assert.match(sql,/deleted_accounts/);
});

test('reset list marks old e-mail requests as approvable and resolves names',async()=>{
 const pool={async query(sql,params){
  if(sql.includes('CREATE TABLE'))return{rows:[]};
  assert.match(sql,/admin_list_accounts\(\)/);
  assert.deepEqual(params,[['pending','sent','error']]);
  return{rows:[
   {id:'2',uid:'u1',email:'a@b.co',status:'sent',username:'melek_daisy'},
   {id:'1',uid:'u2',email:'c@d.co',status:'completed',username:'x'},
  ]};
 }};
 const {rows}=await listPasswordResetLogs(pool);
 assert.deepEqual(rows.map(r=>r.actionable),[true,false]);
});

test('approving an old request without uid finds the account by e-mail',async()=>{
 const updates=[];
 const pool={async query(sql,params){
  if(sql.includes('CREATE TABLE'))return{rows:[]};
  if(sql.startsWith('SELECT uid,email'))return{rows:[{uid:null,email:' Melek@Example.com '}]};
  updates.push({sql,params});return{rows:[],rowCount:1};
 }};
 const calls=[];
 const auth={
  async getUserByEmail(email){calls.push(['byEmail',email]);return{uid:'u9',customClaims:{a:1}};},
  async getUser(){throw new Error('unused');},
  async updateUser(uid,data){calls.push(['update',uid,data.password]);},
  async setCustomUserClaims(uid,claims){calls.push(['claims',uid,claims]);},
 };
 const result=await completePasswordReset(pool,auth,'7');
 const {temporaryPassword,...rest}=result;
 assert.deepEqual(rest,{completed:true,uid:'u9'});
 assert.match(temporaryPassword,/^[A-Za-z0-9_-]{12}$/);
 const claims=calls[2][2];
 assert.deepEqual(calls.slice(0,2),[['byEmail','melek@example.com'],['update','u9',temporaryPassword]]);
 assert.equal(claims.a,1);
 assert.equal(claims.passwordResetRequired,true);
 assert.ok(claims.passwordResetExpires>Date.now()&&claims.passwordResetExpires<=Date.now()+30*60*1000);
 assert.ok(!JSON.stringify([claims,updates]).includes(temporaryPassword));
 assert.match(updates[0].sql,/status='completed',uid=\$2/);
 assert.deepEqual(updates[0].params,['7','u9',['pending','sent','error']]);

 // Aynı işaretle yeni şifre belirleme.
 const done=[];
 const account={
  async getUser(){return{customClaims:claims};},
  async updateUser(uid,data){done.push(['update',uid,data.password]);},
  async setCustomUserClaims(uid,next){done.push(['claims',uid,next]);},
 };
 const session={uid:'u9',authTime:Date.now()};
 await assert.rejects(finishPasswordReset(account,{uid:'u9',authTime:Date.now()-600000},'yeni-sifre-1'),/yeniden giriş/);
 await assert.rejects(finishPasswordReset(account,session,'kisa'),/8–128/);
 await assert.rejects(finishPasswordReset(account,session,undefined),/8–128/);
 await assert.rejects(finishPasswordReset(account,session,temporaryPassword),/aynı olamaz/);
 await assert.rejects(finishPasswordReset(account,{uid:'u9',authTime:claims.passwordResetExpires},'yeni-sifre-1',claims.passwordResetExpires),/süresi doldu/);
 assert.equal(done.length,0);
 assert.deepEqual(await finishPasswordReset(account,session,'yeni-sifre-1'),{ok:true});
 assert.deepEqual(done,[['update','u9','yeni-sifre-1'],['claims','u9',{a:1}]]);
});

test('old 000000 flags count as expired and rules block flagged sessions',async()=>{
 const account={async getUser(){return{customClaims:{passwordResetRequired:true}};}};
 await assert.rejects(finishPasswordReset(account,{uid:'u1',authTime:Date.now()},'yeni-sifre-1'),/süresi doldu/);
 const rules=readFileSync(new URL('../../firestore.rules',import.meta.url),'utf8');
 assert.match(rules,/request\.auth\.token\.get\('passwordResetRequired', false\) != true/);
 assert.equal(rules.match(/request\.auth != null/g).length,1);
});

test('completed or unknown requests cannot be approved again',async()=>{
 const pool={async query(sql){return{rows:[]};}};
 await assert.rejects(completePasswordReset(pool,{},'3'),/Bekleyen istek bulunamadı/);
 await assert.rejects(completePasswordReset(pool,{},'x1'),/geçersiz/);
});

function banPool(){
 const banned=new Map(),queries=[];
 return {banned,queries,async query(sql,params=[]){
  queries.push(sql);
  if(/CREATE TABLE IF NOT EXISTS neural\.banned_accounts/.test(sql))return {rows:[]};
  if(/^INSERT INTO neural\.banned_accounts/.test(sql)){banned.set(params[0],params[1]);return {rows:[],rowCount:1};}
  if(/^DELETE FROM neural\.banned_accounts/.test(sql)){const had=banned.delete(params[0]);return {rows:[],rowCount:had?1:0};}
  if(/AS deleted/.test(sql))return {rows:[{deleted:false,banned:banned.has(params[0])}]};
  if(/FROM neural\.banned_accounts b/.test(sql))return {rows:[...banned].map(([uid,reason])=>({uid,reason,banned_at:'2026-12-07T10:00:00Z',username:'kisi_'+uid}))};
  throw new Error('unexpected sql '+sql);
 }};
}
function fakeAuth(){
 const calls=[];
 return {calls,
  async updateUser(uid,data){calls.push(['update',uid,data.disabled]);},
  async revokeRefreshTokens(uid){calls.push(['revoke',uid]);}};
}

test('banning disables the Firebase account, blocks API access and lists the account',async()=>{
 resetBanSchemaForTest();
 const pool=banPool(),auth=fakeAuth();
 assert.deepEqual(await banAccount(pool,auth,'user123','  spam  ','admin1'),{banned:true});
 assert.equal(pool.banned.get('user123'),'spam');
 assert.deepEqual(auth.calls,[['update','user123',true],['revoke','user123']]);
 assert.deepEqual(await accountAccess(pool,'user123'),{deleted:false,banned:true});
 const list=await listBans(pool);
 assert.deepEqual(list.rows.map(r=>[r.uid,r.reason,r.username]),[['user123','spam','kisi_user123']]);
 // Tablo bir kez olusturulur.
 assert.equal(pool.queries.filter(q=>/CREATE TABLE/.test(q)).length,1);
});

test('unbanning restores access; admin and invalid ids cannot be banned',async()=>{
 resetBanSchemaForTest();
 const pool=banPool(),auth=fakeAuth();
 await banAccount(pool,auth,'user123','',null);
 assert.deepEqual(await unbanAccount(pool,auth,'user123'),{unbanned:true});
 assert.deepEqual(auth.calls.at(-1),['update','user123',false]);
 assert.deepEqual(await accountAccess(pool,'user123'),{deleted:false,banned:false});
 await assert.rejects(unbanAccount(pool,auth,'user123'),/engelli listesinde yok/);
 await assert.rejects(banAccount(pool,auth,'admin1','',"admin1"),/Yönetici/);
 await assert.rejects(banAccount(pool,auth,'bad uid!','',null),/Geçersiz/);
 await assert.rejects(banAccount(pool,auth,'user9','x'.repeat(201),null),/200 karakter/);
});

test('ban still applies when the Firebase user no longer exists',async()=>{
 resetBanSchemaForTest();
 const pool=banPool();
 const auth={async updateUser(){const e=new Error('missing');e.code='auth/user-not-found';throw e;},async revokeRefreshTokens(){}};
 assert.deepEqual(await banAccount(pool,auth,'ghost1','',null),{banned:true});
 assert.equal(pool.banned.has('ghost1'),true);
});

test('password reset requests can be rejected or deleted from the panel',async()=>{
 const queries=[];
 const pool={async query(sql,params){queries.push([sql,params]);
  if(/^UPDATE/.test(sql))return{rowCount:params[0]==='5'?1:0,rows:[]};
  if(/^DELETE/.test(sql))return{rowCount:params[0]==='5'?1:0,rows:[]};
  return{rows:[],rowCount:0};}};
 assert.deepEqual(await rejectPasswordReset(pool,'5'),{rejected:true});
 const reject=queries.find(([sql])=>/^UPDATE/.test(sql));
 assert.match(reject[0],/status='rejected'/);
 assert.deepEqual(reject[1][1],['pending','sent','error']);
 await assert.rejects(rejectPasswordReset(pool,'6'),/Bekleyen istek bulunamadı/);
 assert.deepEqual(await deletePasswordReset(pool,'5'),{deleted:true});
 await assert.rejects(deletePasswordReset(pool,'6'),/İstek bulunamadı/);
 await assert.rejects(deletePasswordReset(pool,"1;DROP"),/geçersiz/);
 await assert.rejects(rejectPasswordReset(pool,'x'),/geçersiz/);
});
