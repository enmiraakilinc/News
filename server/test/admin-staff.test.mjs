// Uygulama içi yönetim uçlarında yetkisiz isteklerin reddedilmesi.
import test from 'node:test';
import assert from 'node:assert/strict';
import {adminAction,accountMe,assertGroupsOpen,panelActor,assertPanelRoute,STAFF_PERMS} from '../src/admin_staff.mjs';

const authAdmin={async updateUser(){},async revokeRefreshTokens(){}};
function fakePool(staff={}){
 const writes=[];
 return {writes,async query(sql,values=[]){
  if(sql.startsWith('SELECT perms'))return {rows:staff[values[0]]?[{perms:staff[values[0]]}]:[]};
  if(sql.startsWith('SELECT reporter'))return {rows:[{reporter:'u',members:'u,boss'}]};
  if(sql.startsWith('SELECT id,reporter'))return {rows:[
   {id:'1',reporter:'u',members:'u,v',reason:'spam',messages:[]},
   {id:'2',reporter:'u',members:'u,boss',reason:'spam',messages:[]}]};
  if(/^(INSERT|UPDATE|DELETE)/.test(sql))writes.push([sql,values]);
  return {rows:[],rowCount:1};
 }};
}
const firestore={doc:()=>({async set(){},async delete(){}})};
const call=(pool,uid,action,body)=>adminAction(action,{pool,authAdmin,firestore,auth:{uid},adminUid:'boss',body});
const forbidden=e=>e.status===403;

test('an ordinary user is refused everywhere and nothing is written',async()=>{
 const pool=fakePool();
 for(const action of ['users','reports','reports/close','ban','unban','staff','photo','groups','group-timeout','group-remove'])
  await assert.rejects(call(pool,'u',action,{uid:'v',reason:'x',perms:STAFF_PERMS,id:'1'}),forbidden,action);
 await assert.rejects(call(pool,'','users'),e=>e.status===401);
 assert.equal(pool.writes.length,0);
});

test('staff only get their own permission and can never grant',async()=>{
 const pool=fakePool({s:['viewReports'],b:['viewUsers','banUsers'],other:['viewUsers']});
 await assert.rejects(call(pool,'s','ban',{uid:'v',reason:'x'}),forbidden);
 await assert.rejects(call(pool,'s','users'),forbidden);
 await assert.rejects(call(pool,'b','reports'),forbidden);
 await assert.rejects(call(pool,'b','staff',{uid:'b',perms:STAFF_PERMS}),forbidden);
 await assert.rejects(call(pool,'b','ban',{uid:'other',reason:'x'}),forbidden);
 await assert.rejects(call(pool,'b','ban',{uid:'boss',reason:'x'}),e=>e.status===400);
 await assert.rejects(call(pool,'b','ban',{uid:'v',reason:' '}),e=>e.status===400);
 assert.deepEqual((await call(pool,'s','reports')).rows.map(r=>r.id),['1']);
 await assert.rejects(call(pool,'s','reports/close',{id:'2'}),forbidden);
 assert.deepEqual(await call(pool,'b','ban',{uid:'v',reason:'spam'}),{banned:true});
});

test('the founder grants; only known permissions are stored',async()=>{
 const pool=fakePool();
 assert.deepEqual((await call(pool,'boss','staff',{uid:'v',perms:['banUsers']})).perms,['banUsers','viewReports']);
 assert.deepEqual((await call(pool,'boss','staff',{uid:'v',perms:['timeoutGroup']})).perms,['timeoutGroup','viewGroups']);
 await assert.rejects(call(pool,'boss','staff',{uid:'v',perms:['root']}),e=>e.status===400);
 await assert.rejects(call(pool,'boss','staff',{uid:'boss',perms:[]}),e=>e.status===400);
 assert.equal((await call(pool,'boss','reports')).rows.length,2);
});

test('staff cannot change or lift a founder ban; timed bans are limited to known durations',async()=>{
 for(const bannedBy of ['boss',null]){
  const pool=fakePool({b:['banUsers']}),query=pool.query;
  pool.query=async(sql,values)=>sql.startsWith('SELECT banned_by')?{rows:[{banned_by:bannedBy}]}:query(sql,values);
  await assert.rejects(call(pool,'b','unban',{uid:'v'}),forbidden);
  await assert.rejects(call(pool,'b','ban',{uid:'v',reason:'x',hours:1}),forbidden);
  assert.equal(pool.writes.length,0);
  assert.deepEqual(await call(pool,'boss','unban',{uid:'v'}),{unbanned:true});
 }
 const pool=fakePool({b:['banUsers']});
 await assert.rejects(call(pool,'b','ban',{uid:'v',reason:'x',hours:2}),e=>e.status===400);
 await call(pool,'b','ban',{uid:'v',reason:'x',hours:24});
 const [,values]=pool.writes.find(([sql])=>sql.startsWith('INSERT INTO neural.banned_accounts'));
 assert.ok(values[2]>new Date());
 assert.equal(values[3],'b');
});

test('a timed-out group accepts no new message but read receipts still pass',async()=>{
 const pool={async query(){return {rows:[{}]};}};
 const op=fields=>({operations:[{path:'chats/g/messages/m',type:'update',fields}]});
 await assert.rejects(assertGroupsOpen(pool,op({text:{}})),forbidden);
 await assertGroupsOpen(pool,op({readBy:{}}));
});

test('account/me returns only the role and permissions',async()=>{
 const pool=fakePool({s:['viewReports']});
 assert.deepEqual(await accountMe(pool,{uid:'v'},'boss'),{admin:false,perms:[],panel:false});
 assert.deepEqual(await accountMe(pool,{uid:'s'},'boss'),{admin:false,perms:['viewReports'],panel:false});
 assert.deepEqual(await accountMe(pool,{uid:'boss'},'boss'),{admin:true,perms:STAFF_PERMS,panel:true});
});

test('panel entry needs webPanel and opens only the chosen sections',async()=>{
 const pool=fakePool({s:['viewReports'],w:['webPanel'],r:['webPanel','panel.reports.view']});
 await assert.rejects(panelActor(pool,'s','boss'),forbidden);
 await assert.rejects(panelActor(pool,'u','boss'),forbidden);
 const empty=await panelActor(pool,'w','boss');
 assert.throws(()=>assertPanelRoute(empty,'GET','reports'),forbidden);
 const reader=await panelActor(pool,'r','boss');
 assertPanelRoute(reader,'GET','reports');
 for(const [method,route] of [['POST','reports/close'],['GET','logs'],['POST','password'],['POST','rollback'],
   ['POST','accounts/delete'],['POST','password-reset-approve'],['GET','message']])
  assert.throws(()=>assertPanelRoute(reader,method,route),forbidden,route);
 assert.deepEqual((await call(pool,'boss','staff',{uid:'v',perms:['panel.bans.manage']})).perms,[]);
 assert.deepEqual((await call(pool,'boss','staff',{uid:'v',perms:['webPanel','panel.bans.manage']})).perms,
  ['webPanel','panel.bans.manage','panel.bans.view']);
});
