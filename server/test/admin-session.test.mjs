// Yonetim paneli oturumu ve sifre degistirme sinamasi.
import test from 'node:test';
import assert from 'node:assert/strict';
import {AdminPanelAuth,cookieValue,sessionCookie,clearedSessionCookie,resetAdminFailuresForTest,SESSION_LIFETIME_MS} from '../src/admin_session.mjs';

const secret='panel-sifresi-123';

function fakePool(){
 const state={row:null,queries:[]};
 return {state,async query(sql,params){
  state.queries.push(sql);
  if(/^SELECT salt,hash/.test(sql))return {rows:state.row?[state.row]:[]};
  if(/^INSERT INTO neural\.admin_panel_auth/.test(sql)){state.row={salt:params[0],hash:params[1]};return {rows:[]};}
  return {rows:[]};
 }};
}
function auth({now=1_000_000,pool=fakePool(),env=secret}={}){
 const clock={now};
 return {clock,pool,panel:new AdminPanelAuth(pool,env,{now:()=>clock.now})};
}

test('correct panel password yields a valid session that expires in two hours',async()=>{
 resetAdminFailuresForTest();
 const {panel,clock}=auth();
 const {value}=await panel.login(secret,'1.1.1.1');
 assert.equal(await panel.valid(value),true);
 clock.now+=SESSION_LIFETIME_MS+1;
 assert.equal(await panel.valid(value),false);
 const other=new AdminPanelAuth(fakePool(),'baska-sifre-456',{now:()=>1_000_000});
 assert.equal(await other.valid(value),false);
});

test('a panel ticket works once and yields a session bound to the account',async()=>{
 const {panel,clock}=auth();
 const ticket=panel.issueTicket('veli');
 const {value}=await panel.redeem(ticket);
 assert.deepEqual(await panel.session(value),{uid:'veli'});
 assert.equal(await panel.session(value.replace('veli','boss')),null);
 await assert.rejects(panel.redeem(ticket),e=>e.status===401);
 const late=panel.issueTicket('veli');
 clock.now+=61_000;
 await assert.rejects(panel.redeem(late),e=>e.status===401);
});

test('session cookie is a browser-session cookie and logout clears it',()=>{
 const cookie=sessionCookie('abc.def');
 assert.match(cookie,/HttpOnly; Secure; SameSite=Strict/);
 assert.doesNotMatch(cookie,/Max-Age/);
 assert.match(clearedSessionCookie(),/neural_admin=; .*Max-Age=0/);
});

test('tampered or missing cookies are rejected',async()=>{
 resetAdminFailuresForTest();
 const {panel}=auth();
 const {value}=await panel.login(secret,'1.1.1.2');
 const [expires,signature]=value.split('.');
 assert.equal(await panel.valid(String(Number(expires)+1)+'.'+signature),false);
 assert.equal(await panel.valid(null),false);
 assert.equal(await panel.valid('abc'),false);
});

test('wrong passwords are limited per address',async()=>{
 resetAdminFailuresForTest();
 const {panel}=auth();
 for(let i=0;i<5;i++)await assert.rejects(panel.login('yanlis','9.9.9.9'),/yanlis/);
 await assert.rejects(panel.login(secret,'9.9.9.9'),/Cok fazla/);
 assert.ok((await panel.login(secret,'8.8.8.8')).value);
});

test('unset server password refuses login',async()=>{
 const {panel}=auth({env:''});
 await assert.rejects(panel.login('x','1.1.1.3'),/NEURAL_PANEL_PASS/);
});

test('password change needs the current password and ends every open session',async()=>{
 resetAdminFailuresForTest();
 const {panel,pool}=auth();
 const before=await panel.login(secret,'2.2.2.2');
 await assert.rejects(panel.change('yanlis-sifre','yeni-guclu-sifre-1','2.2.2.2'),/Mevcut sifre yanlis/);
 await assert.rejects(panel.change(secret,'kisa','2.2.2.2'),/en az 10/);
 await assert.rejects(panel.change(secret,secret,'2.2.2.2'),/en az 10|ayni/);
 await assert.rejects(panel.change(secret,' bosluklu-sifre ','2.2.2.2'),/bosluk/);
 assert.deepEqual(await panel.change(secret,'yeni-guclu-sifre-1','2.2.2.2'),{changed:true});
 // Hash saklanir, duz sifre saklanmaz.
 assert.match(pool.state.row.hash,/^[a-f0-9]{64}$/);
 assert.notEqual(pool.state.row.hash,'yeni-guclu-sifre-1');
 assert.equal(await panel.valid(before.value),false);
 await assert.rejects(panel.login(secret,'2.2.2.2'),/yanlis/);
 const after=await panel.login('yeni-guclu-sifre-1','2.2.2.2');
 assert.equal(await panel.valid(after.value),true);
});

test('a restarted server reads the changed password from the database',async()=>{
 resetAdminFailuresForTest();
 const {panel,pool}=auth();
 await panel.change(secret,'kalici-yeni-sifre-2','3.3.3.3');
 const restarted=new AdminPanelAuth(pool,secret,{now:()=>1_000_000});
 await assert.rejects(restarted.login(secret,'3.3.3.4'),/yanlis/);
 assert.ok((await restarted.login('kalici-yeni-sifre-2','3.3.3.4')).value);
});

test('cookie header parsing finds the admin cookie',()=>{
 assert.equal(cookieValue('a=1; neural_admin=xyz.abc; b=2'),'xyz.abc');
 assert.equal(cookieValue(''),null);
});
