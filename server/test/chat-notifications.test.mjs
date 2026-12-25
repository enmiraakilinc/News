// Sunucu kuralının otomatik sınamasıdır.
import test from 'node:test';
import assert from 'node:assert/strict';
import {Services} from '../src/services.mjs';

const encoded=value=>({stringValue:value});
const chat={members:{arrayValue:{values:[encoded('sender'),encoded('recipient')]} }};

test('new immediate chat messages push only a generic event to recipient devices',async()=>{
 const sent=[];
 const service=new Services({}, {push:async message=>{sent.push(message);return true;}});
 service.store={
  get:async path=>path==='chats/direct'?chat:
   path==='chats/direct/messages/message'?{scheduled:{booleanValue:false}}:null,
  list:async path=>path==='chatAccounts/recipient/chatDevices'?[{token:encoded('fcm-device-token-123456789')}]:[],
 };
 await service.notifyChatMessages(['chats/direct/messages/message'],{uid:'sender'},'request-id');
 assert.equal(sent.length,1);
 assert.deepEqual(sent[0].data,{
  type:'chat',recipientUid:'recipient',chatId:'direct',messageId:'message',eventId:'request-id_message',
 });
 assert.equal(sent[0].data.text,undefined);
 assert.equal(sent[0].android.priority,'HIGH');
 // Telefon Doze/cevrimdisi kalsa bile bildirim 1 saat bekletilir (Worker izin listesiyle ayni).
 assert.equal(sent[0].android.ttl,'3600s');
});

test('a banned account receives no chat push and can neither wake nor be woken',async()=>{
 const sent=[];
 const service=new Services({}, {push:async message=>{sent.push(message);return true;},isBanned:async uid=>uid==='recipient'});
 service.store={
  get:async path=>path==='chats/direct'?chat:{scheduled:{booleanValue:false},members:chat.members},
  list:async()=>[{token:encoded('fcm-device-token-123456789')}],
 };
 await service.notifyChatMessages(['chats/direct/messages/message'],{uid:'sender'},'request-id');
 for(const [from,to] of [['sender','recipient'],['recipient','sender']])
  await assert.rejects(service.nudge('/nudge',{sourceKey:'chat/direct',recipientUid:to},{uid:from}),e=>e.status===403);
 assert.equal(sent.length,0);
});

test('scheduled and non-chat documents do not send push notifications',async()=>{
 const sent=[];
 const service=new Services({}, {push:async message=>{sent.push(message);return true;}});
 service.store={
  get:async()=>({scheduled:{booleanValue:true}}),
  list:async()=>[{token:encoded('fcm-device-token-123456789')}],
 };
 await service.notifyChatMessages(['chats/direct/messages/later','couples/pair/letters/letter'],{uid:'sender'},'request-id');
 assert.deepEqual(sent,[]);
});

test('message pushes fan out concurrently while retaining the generic payload',async()=>{
 let active=0,maximum=0;
 const service=new Services({}, {push:async message=>{
  active++;maximum=Math.max(maximum,active);
  await new Promise(resolve=>setTimeout(resolve,5));
  active--;
  return message.data.type==='chat';
 }});
 service.store={
  get:async path=>path==='chats/direct'?chat:{scheduled:{booleanValue:false}},
  list:async()=>Array.from({length:5},(_,index)=>({token:encoded('fcm-device-token-'+index+'-123456')})),
 };
 await service.notifyChatMessages(['chats/direct/messages/message'],{uid:'sender'},'request-id');
 assert.equal(maximum,5);
});

test('multiple message notifications are sent once each in bounded batches',async()=>{
 const sent=[];let active=0,maximum=0;
 const service=new Services({}, {push:async message=>{
  active++;maximum=Math.max(maximum,active);
  sent.push(message);
  await new Promise(resolve=>setTimeout(resolve,5));
  active--;
  return true;
 }});
 service.store={
  get:async path=>path==='chats/direct'?chat:{scheduled:{booleanValue:false}},
  list:async()=>Array.from({length:5},(_,index)=>({token:encoded('fcm-device-token-'+index+'-123456')})),
 };
 await service.notifyChatMessages([
  'chats/direct/messages/first',
  'chats/direct/messages/second',
  'chats/direct/messages/third',
  'chats/direct/messages/third',
 ],{uid:'sender'},'request-id');
 assert.equal(sent.length,15);
 assert.equal(maximum,10);
 assert.deepEqual(
  sent.map(message=>message.data.messageId).sort(),
  [...Array(5).fill('first'),...Array(5).fill('second'),...Array(5).fill('third')].sort(),
 );
});

test('recipients without a registered chat device are reported as no targets',async()=>{
 const sent=[],warns=[],originalWarn=console.warn;
 console.warn=(...args)=>warns.push(args.join(' '));
 try{
  const service=new Services({}, {push:async message=>{sent.push(message);return true;}});
  service.store={
   get:async path=>path==='chats/direct'?chat:{scheduled:{booleanValue:false}},
   list:async()=>[],
  };
  await service.notifyChatMessages(['chats/direct/messages/message'],{uid:'sender'},'request-id');
 }finally{
  console.warn=originalWarn;
 }
 assert.equal(sent.length,0);
 const events=warns.filter(warn=>warn.includes('chat_notification_no_targets'));
 assert.equal(events.length,1);
 assert.equal(JSON.parse(events[0]).chatId,'direct');
});

test('an unreadable message document is reported instead of silently skipped',async()=>{
 const warns=[],originalWarn=console.warn;
 console.warn=(...args)=>warns.push(args.join(' '));
 try{
  const service=new Services({}, {push:async()=>true});
  service.store={get:async path=>path==='chats/direct'?chat:null,list:async()=>[]};
  await service.notifyChatMessages(['chats/direct/messages/message'],{uid:'sender'},'request-id');
 }finally{
  console.warn=originalWarn;
 }
 assert.equal(warns.filter(warn=>warn.includes('chat_notification_message_unreadable')).length,1);
});

test('newest chat devices first and unregistered tokens are skipped afterwards',async()=>{
 const sent=[];
 const service=new Services({}, {push:async message=>{
  sent.push(message.token);
  if(message.token.startsWith('dead'))throw Object.assign(new Error('push_http_410'),{code:'http_410'});
  return true;
 }});
 const device=(token,at)=>({token:encoded(token),updatedAt:{timestampValue:at}});
 service.store={
  get:async path=>path==='chats/direct'?chat:{scheduled:{booleanValue:false}},
  list:async()=>[device('dead-token-old-123456789','2026-11-13T22:15:13Z'),device('live-token-new-123456789','2026-12-06T18:30:00Z')],
 };
 const errors=console.error;console.error=()=>{};
 try{
  await service.notifyChatMessages(['chats/direct/messages/a'],{uid:'sender'},'r1');
  assert.deepEqual(sent,['live-token-new-123456789','dead-token-old-123456789']);
  sent.length=0;
  await service.notifyChatMessages(['chats/direct/messages/b'],{uid:'sender'},'r2');
  assert.deepEqual(sent,['live-token-new-123456789']);
 }finally{console.error=errors;}
});
