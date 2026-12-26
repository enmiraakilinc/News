// Sabit mesaj ve bir kez acilan fotograf yazma kurallari.
import test from 'node:test';
import assert from 'node:assert/strict';
import {authorizeWrite,Instant} from '../src/write_policy.mjs';
const now=Instant.parse('2026-12-26T12:00:00Z');
const chat={group:false,members:['alice','bob']};
const media={owner:'alice',chatId:'direct',coupleId:null,name:'foto',kind:'photo',size:10,chunks:1,
 createdAt:now,ready:true,downloadable:false,viewOnce:true};
const docs={'chats/direct':chat,'chats/direct/messages/m1':{sender:'alice'},'chatMedia/once':media};
const run=(path,a,b,uid='bob',source=docs)=>authorizeWrite({path,before:a,after:b,uid,now,
 read:async p=>source[p],readAfter:async p=>source[p]});
const denied=p=>assert.rejects(p,e=>e.status===403);

test('members pin at most three existing messages',async()=>{
 await run('chats/direct',chat,{...chat,pins:['m1']});
 await run('chats/direct',{...chat,pins:['m1']},{...chat,pins:[]},'alice');
 await denied(run('chats/direct',chat,{...chat,pins:['yok']}));
 await denied(run('chats/direct',chat,{...chat,pins:['m1','m1']}));
 await denied(run('chats/direct',{...chat,pins:['a','b','c']},{...chat,pins:['a','b','c','m1']}));
 await denied(run('chats/direct',chat,{...chat,pins:['m1']},'mallory'));
 await denied(run('chats/direct',chat,{...chat,pins:['m1'],title:'x'}));
});

test('view once upload has no preview and cannot be downloadable',async()=>{
 const fresh={...media,ready:false};
 await run('chatMedia/once',null,fresh,'alice');
 await denied(run('chatMedia/once',null,{...fresh,downloadable:true},'alice'));
 await denied(run('chatMedia/once',null,{...fresh,kind:'video'},'alice'));
 await denied(run('chatMedia/once/preview/image',null,{bytes:Buffer.from('x')},'alice',{...docs,'chatMedia/once':fresh}));
});

test('recipient opens once; sender cannot open or loosen it',async()=>{
 const opened={...media,opened:{bob:now}};
 await run('chatMedia/once',media,opened);
 await denied(run('chatMedia/once',opened,{...media,opened:{bob:now}}));
 await denied(run('chatMedia/once',opened,media));
 await denied(run('chatMedia/once',media,{...media,opened:{alice:now}},'alice'));
 await denied(run('chatMedia/once',media,{...media,downloadable:true},'alice'));
 await denied(run('chatMedia/once',media,{...media,expiresAt:now.add(999999999)},'alice'));
});

test('chunks can be deleted by the recipient only after opening',async()=>{
 const chunk={bytes:Buffer.from('x')};
 await denied(run('chatMedia/once/chunks/0',chunk,null));
 await run('chatMedia/once/chunks/0',chunk,null,'bob',{...docs,'chatMedia/once':{...media,opened:{bob:now}}});
});
