// Bilgisayardan panele tek kullanımlık giriş kodu sınaması.
import test from 'node:test';
import assert from 'node:assert/strict';
import {AdminPanelAuth,resetAdminFailuresForTest,CODE_LIFETIME_MS,CODE_MAX_MISSES} from '../src/admin_session.mjs';

function setup(){
 resetAdminFailuresForTest();
 const clock={now:10_000_000};
 const panel=new AdminPanelAuth({query:async()=>({rows:[]})},'panel-sifresi-123',{now:()=>clock.now});
 return {clock,panel};
}
const refused=e=>e.status===401;

test('a code is readable, works once and opens a session for that account',async()=>{
 const {panel}=setup();
 const code=panel.issueCode('veli');
 assert.match(code,/^[2-9A-HJKMNP-Z]{4}(-[2-9A-HJKMNP-Z]{4}){2}$/);
 // Küçük harf ve tiresiz yazım da kabul edilir.
 const {value}=await panel.redeemCode(code.toLowerCase().replaceAll('-',' '),'1.1.1.1');
 assert.deepEqual(await panel.session(value),{uid:'veli'});
 await assert.rejects(panel.redeemCode(code,'1.1.1.1'),refused);
});

test('an expired or replaced code is refused',async()=>{
 const {panel,clock}=setup();
 const first=panel.issueCode('veli'),second=panel.issueCode('veli');
 await assert.rejects(panel.redeemCode(first,'1.1.1.1'),refused);
 clock.now+=CODE_LIFETIME_MS;
 await assert.rejects(panel.redeemCode(second,'1.1.1.1'),refused);
});

test('wrong codes are limited per address and burn open codes',async()=>{
 const {panel}=setup();
 const code=panel.issueCode('veli');
 for(let i=0;i<5;i++)await assert.rejects(panel.redeemCode('yanlis','9.9.9.9'),refused);
 await assert.rejects(panel.redeemCode(code,'9.9.9.9'),e=>e.status===429);
 for(let i=5;i<CODE_MAX_MISSES;i++)await assert.rejects(panel.redeemCode('yanlis','8.8.8.'+i),refused);
 await assert.rejects(panel.redeemCode(code,'7.7.7.7'),refused);
});

test('revoking panel access ends the session and the open code',async()=>{
 const {panel,clock}=setup();
 const {value}=await panel.redeemCode(panel.issueCode('veli'),'1.1.1.1');
 const open=panel.issueCode('veli');
 panel.revoke('veli');
 assert.equal(await panel.session(value),null);
 await assert.rejects(panel.redeemCode(open,'1.1.1.1'),refused);
 // Yetki yeniden verilince yeni kodla girilebilir.
 clock.now+=1;
 const again=await panel.redeemCode(panel.issueCode('veli'),'1.1.1.1');
 assert.deepEqual(await panel.session(again.value),{uid:'veli'});
});
