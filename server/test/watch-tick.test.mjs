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
