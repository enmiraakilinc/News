// watch_tick hata yolunun kapsam hatası vermemesini sınar.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const src=readFileSync(new URL('../src/main.mjs',import.meta.url),'utf8');
test('watch receives request and never leaves rejected tick promises',()=>{
 assert.match(src,/async function watch\(body,auth,response,request\)/);
 assert.match(src,/await watch\(body,auth,response,request\)/);
 assert.match(src,/logRequestFailure\(e,request,'watch_tick'\)/);
 assert.doesNotMatch(src,/void tick\(\)/);
});
test('only the own ban record and account deletion are open to a banned account',()=>{
 assert.match(src,/if\(access\.banned&&!allowBanned\)throw/);
 assert.match(src,/accountAccess\(pool,auth\.uid\)\)\.banned\)\{response\.end\(\)/);
 assert.deepEqual(src.match(/\{allowBanned:[^}]*\}/g),
  ['{allowBanned:true}',"{allowBanned:url.pathname==='/account/delete'}"]);
});
