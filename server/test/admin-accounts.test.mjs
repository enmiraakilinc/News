// Yonetim paneli hesap listesinin otomatik sinamasidir.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {listAccounts,listPasswordResetLogs,completePasswordReset} from '../src/admin_accounts.mjs';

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
 assert.deepEqual(result,{completed:true,uid:'u9'});
 assert.deepEqual(calls,[['byEmail','melek@example.com'],['update','u9','000000'],['claims','u9',{a:1,passwordResetRequired:true}]]);
 assert.match(updates[0].sql,/status='completed',uid=\$2/);
 assert.deepEqual(updates[0].params,['7','u9',['pending','sent','error']]);
});

test('completed or unknown requests cannot be approved again',async()=>{
 const pool={async query(sql){return{rows:[]};}};
 await assert.rejects(completePasswordReset(pool,{},'3'),/Bekleyen istek bulunamadı/);
 await assert.rejects(completePasswordReset(pool,{},'x1'),/geçersiz/);
});
