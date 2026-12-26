import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,readdirSync} from 'node:fs';

const dir=new URL('../sql/',import.meta.url);
const read=name=>readFileSync(new URL(name,dir),'utf8');

// Metin denetimi: gerçek davranış için test/purge-shared-space.sql PostgreSQL'de çalıştırılır.
test('The last purge_account definition keeps shared spaces that have other members',()=>{
 const last=readdirSync(dir).filter(name=>name.endsWith('.sql')).sort()
  .filter(name=>read(name).includes('FUNCTION neural.purge_account(')).at(-1);
 const sql=read(last);
 assert.match(sql,/collection_id='chats' OR NOT EXISTS\(/);
 assert.match(sql,/WHERE collection_id='couples' AND parent_path='couples'/);
});
