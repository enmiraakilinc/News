import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const read=file=>readFileSync(new URL(file,import.meta.url),'utf8');

test('nginx JSON cevaplarını 1 KB üstünde sıkıştırır, akış ve medyayı sıkıştırmaz',()=>{
 const conf=read('../deploy/nginx.conf');
 assert.match(conf,/^\s*gzip on;/m);
 assert.match(conf,/^\s*gzip_min_length 1024;/m);
 const types=conf.match(/^\s*gzip_types ([^;]+);/m)[1].split(/\s+/);
 assert.ok(types.includes('application/json'));
 for(const type of ['*','text/event-stream','application/octet-stream'])assert.ok(!types.includes(type),type);
});

// main.mjs içe aktarılınca sunucuyu başlattığı için kaynak metinden denetlenir.
test('JSON cevabı content-length taşır, 1 KB sınırı buna bağlı',()=>{
 const send=read('../src/main.mjs').match(/function send\(response,status,body\) \{[\s\S]*?\n\}/)[0];
 assert.match(send,/'content-length':Buffer\.byteLength\(data\)/);
});
