// Şikâyet kanıtı, liste, kapatma ve temizlik sınaması.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {reportAbuse,listReports,closeReport} from '../src/admin_accounts.mjs';
import {ServiceStore} from '../src/service_store.mjs';

const file=name=>readFileSync(new URL('../'+name,import.meta.url),'utf8');

test('the server reads the evidence itself and ignores messages sent by the client',async()=>{
 const inserted=[];
 const client={release(){},async query(sql){
  if(!sql.startsWith('SELECT'))return {rows:[]};
  assert.match(sql,/LIMIT 10$/);
  return {rows:[{fields:{sender:{stringValue:'v'},text:{stringValue:'ikinci'}}},{fields:{sender:{stringValue:'u'},text:{stringValue:'ilk'}}}]};
 }};
 const store=new ServiceStore({connect:async()=>client});
 store.get=async()=>({members:{arrayValue:{values:[{stringValue:'u'},{stringValue:'v'}]}}});
 await reportAbuse({query:async(sql,values)=>{inserted.push(values);return {rows:[]};}},store,{uid:'u'},
  {chatId:'c1',reason:'spam',messages:[{sender:'v',text:'uydurma'}]});
 assert.deepEqual(JSON.parse(inserted[0][4]).map(m=>m.text),['ilk','ikinci']);
});

test('report list names both sides; bad ids are refused',async()=>{
 const pool={async query(sql){
  if(sql.includes('admin_list_accounts'))return {rows:[{uid:'v',username:'veli'}]};
  return {rows:[{id:'1',reporter:'u',members:'u,v',reason:'spam',messages:[{sender:'v',text:'<img src=x>'}]}]};
 }};
 const {rows}=await listReports(pool);
 assert.deepEqual(rows[0].targets,[{uid:'v',name:'veli'}]);
 assert.equal(rows[0].messages[0].name,'veli');
 await assert.rejects(listReports(pool,'bad uid!'),e=>e.status===400);
 await assert.rejects(closeReport(pool,'1;drop'),e=>e.status===400);
});

test('account deletion, 90 day retention and safe rendering are wired',()=>{
 assert.match(file('sql/019_abuse_report_messages.sql'),/AFTER INSERT ON neural\.deleted_accounts/);
 assert.match(file('src/admin_accounts.mjs'),/DELETE FROM neural\.abuse_reports WHERE reported_at<now\(\)-interval '90 days'/);
 assert.match(file('src/main.mjs'),/await pruneReports\(pool\)/);
 assert.doesNotMatch(file('../admin-panel/panel.js'),/innerHTML|insertAdjacentHTML/);
});
