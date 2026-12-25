// Canli konum ve sonradan indirme izni kurallarinin sinamasi.
import test from 'node:test';
import assert from 'node:assert/strict';
import {authorizeWrite,Instant} from '../src/write_policy.mjs';
const now=Instant.parse('2026-12-26T12:00:00Z');
const source={'chats/direct':{members:['alice','bob']}};
const run=(path,a,b,uid='alice')=>authorizeWrite({path,before:a,after:b,uid,now,
 read:async p=>source[p],readAfter:async p=>source[p]});
const denied=p=>assert.rejects(p,e=>e.status===403);

test('live location: allowed durations, owner-only position updates, expiry',async()=>{
 const share={owner:'alice',chatId:'direct',coupleId:null,latitude:41,longitude:29,createdAt:now,liveMinutes:15};
 const path='sharedLocations/a';
 for(const liveMinutes of [15,60,480])await run(path,null,{...share,liveMinutes});
 await denied(run(path,null,{...share,liveMinutes:1440}));
 const moved={...share,latitude:41.5,updatedAt:now};
 await run(path,share,moved);
 await denied(run(path,share,moved,'bob'));
 await denied(run(path,share,{...moved,liveMinutes:480}));
 await denied(run(path,share,{...moved,latitude:91}));
 const old={...share,createdAt:now.add(-15*60000)};
 await denied(run(path,old,{...old,latitude:41.5,updatedAt:now}));
 const {liveMinutes,...single}=share;
 await denied(run(path,single,{...single,latitude:41.5,updatedAt:now}));
 // Baskasi canli kaydi ancak kendi suresi dolunca silebilir.
 await denied(run(path,{...share,liveMinutes:480,createdAt:now.add(-3600000)},null,'bob'));
 await run(path,old,null,'bob');
});

test('only the sender changes downloadable on a sent photo or video',async()=>{
 const photo={owner:'alice',chatId:'direct',coupleId:null,name:'a.jpg',kind:'photo',size:10,chunks:1,createdAt:now,ready:true};
 const off={...photo,downloadable:false};
 await run('chatMedia/a',photo,off);
 await run('chatMedia/a',off,{...off,downloadable:true});
 await denied(run('chatMedia/a',photo,off,'bob'));
 await denied(run('chatMedia/a',off,{...off,downloadable:true},'bob'));
 await denied(run('chatMedia/a',photo,{...photo,downloadable:'no'}));
 await denied(run('chatMedia/a',{...photo,kind:'file'},{...off,kind:'file'}));
 await denied(run('chatMedia/a',photo,{...off,name:'b.jpg'}));
});
