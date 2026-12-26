// Sunucu kuralının otomatik sınamasıdır.
import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,readFile,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {privateUpdate,listReleases,activateRelease} from '../src/updates.mjs';

test('rollback list shows newest 3 with APK plus the active one, catalog keeps all',async()=>{
 const directory=await mkdtemp(join(tmpdir(),'neural-releases-'));
 try{
  // 1.0.6'nın APK'si yok; listede görünmemeli ama katalogdan da silinmemeli.
  const catalog=[1,2,3,4,5,6].map(n=>({name:'1.0.'+n,code:n,sha256:'a'.repeat(64)}));
  await writeFile(join(directory,'catalog.json'),JSON.stringify(catalog));
  for(const n of [1,2,3,4,5])await writeFile(join(directory,`1.0.${n}.apk`),'apk');
  const store={get:async()=>null,setPrivateAppVersion:async()=>{}};
  const names=async()=>(await listReleases(store,directory)).releases.map(item=>item.name);

  assert.deepEqual(await names(),['1.0.5','1.0.4','1.0.3']);
  await activateRelease(store,'1.0.1',directory);
  assert.deepEqual(await names(),['1.0.5','1.0.4','1.0.3','1.0.1']);
  const saved=JSON.parse(await readFile(join(directory,'catalog.json'),'utf8'));
  assert.deepEqual(saved.map(item=>item.code),[6,5,4,3,2,1]);
  await assert.rejects(activateRelease(store,'1.0.6',directory),{status:404});
 }finally{
  await rm(directory,{recursive:true,force:true});
 }
});

test('private update metadata keeps the APK URL on the API origin',async()=>{
 const directory=await mkdtemp(join(tmpdir(),'neural-updates-'));
 try{
  await writeFile(join(directory,'1.16.4.apk'),'test apk');
  const store={get:async path=>path.startsWith('updateAccess/')
   ?{enabled:{booleanValue:true}}
   :{name:{stringValue:'1.16.4'},sha256:{stringValue:'a'.repeat(64)},code:{integerValue:'2085'},notes:{stringValue:'Test'}}};
  const response={writeHead(status,headers){this.status=status;this.headers=headers;},end(body){this.body=body;}};
  const requestUrl=new URL('https://updates.test/updates/latest');

  await privateUpdate(store,{uid:'test-user'},requestUrl,response,{directory});

  assert.equal(response.status,200);
  assert.equal(JSON.parse(response.body).url,'https://updates.test/updates/apk?version=1.16.4');
 }finally{
  await rm(directory,{recursive:true,force:true});
 }
});
