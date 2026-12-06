import test from 'node:test';
import assert from 'node:assert/strict';
import {adminLogin,adminSessionValid,cookieValue,sessionCookie,resetAdminFailuresForTest} from '../src/admin_session.mjs';

const secret='panel-sifresi-123';

test('correct panel password yields a valid, expiring session',()=>{
 resetAdminFailuresForTest();
 const now=1_000_000;
 const {value,maxAge}=adminLogin(secret,secret,'1.1.1.1',now);
 assert.equal(adminSessionValid(secret,value,now+1000),true);
 assert.equal(adminSessionValid(secret,value,now+maxAge*1000+1),false);
 assert.equal(adminSessionValid('baska-sifre-456',value,now+1000),false);
 assert.match(sessionCookie(value,maxAge),/HttpOnly; Secure; SameSite=Strict/);
});

test('tampered or missing cookies are rejected',()=>{
 const now=1_000_000;
 const {value}=adminLogin(secret,secret,'1.1.1.2',now);
 const [expires,signature]=value.split('.');
 assert.equal(adminSessionValid(secret,String(Number(expires)+1)+'.'+signature,now),false);
 assert.equal(adminSessionValid(secret,null,now),false);
 assert.equal(adminSessionValid(secret,'abc',now),false);
});

test('wrong passwords are limited per address',()=>{
 resetAdminFailuresForTest();
 for(let i=0;i<5;i++)assert.throws(()=>adminLogin(secret,'yanlis',"9.9.9.9",1000),/yanlis/);
 assert.throws(()=>adminLogin(secret,secret,'9.9.9.9',1000),/Cok fazla/);
 assert.ok(adminLogin(secret,secret,'8.8.8.8',1000).value);
});

test('unset server password refuses login',()=>{
 assert.throws(()=>adminLogin(undefined,'x','1.1.1.3'),/NEURAL_PANEL_PASS/);
});

test('cookie header parsing finds the admin cookie',()=>{
 assert.equal(cookieValue('a=1; neural_admin=xyz.abc; b=2'),'xyz.abc');
 assert.equal(cookieValue(''),null);
});
