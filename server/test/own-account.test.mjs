import test from 'node:test';
import assert from 'node:assert/strict';
import {deleteOwnAccount,reportAbuse,purgeAccount} from '../src/admin_accounts.mjs';

test('Own deletion refuses the admin account and stale password sessions',async()=>{
 await assert.rejects(deleteOwnAccount(null,null,null,{uid:'admin'},'admin'),e=>e.status===400);
 await assert.rejects(deleteOwnAccount(null,null,null,{uid:'u',email:'a@b.c',authTime:0},'admin'),e=>e.status===401);
});

test('Only a chat member can file a report',async()=>{
 const inserted=[];
 const pool={query:async(sql,values)=>{if(sql.startsWith('INSERT'))inserted.push(values);return {rows:[]};}};
 const store={get:async()=>({members:{arrayValue:{values:[{stringValue:'u'},{stringValue:'v'}]}}}),lastMessages:async()=>[]};
 await assert.rejects(reportAbuse(pool,store,{uid:'x'},{chatId:'c1',reason:'spam'}),e=>e.status===403);
 await assert.rejects(reportAbuse(pool,store,{uid:'u'},{chatId:'c1',reason:' '}),e=>e.status===400);
 await reportAbuse(pool,store,{uid:'u'},{chatId:'c1',reason:'spam'});
 assert.deepEqual(inserted,[['u','c1','u,v','spam','[]']]);
});

test('A failed sign-in removal deletes nothing; a failed Firestore cleanup does not stop deletion',async()=>{
 const queries=[],pool={query:async sql=>{queries.push(sql);return {rows:[]};}};
 const broken={doc(){throw Object.assign(new Error('no credential'),{code:7});}};
 await assert.rejects(purgeAccount(pool,broken,{deleteUser:async()=>{throw new Error('down');}},'u1'));
 assert.equal(queries.length,0);
 assert.equal((await purgeAccount(pool,broken,{deleteUser:async()=>{}},'u1')).deleted,true);
 assert.equal(queries.length,1);
});
