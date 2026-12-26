// Aklımdasın ve "sıra sende" bildirimlerinin sınamasıdır.
import test from 'node:test';
import assert from 'node:assert/strict';
import {Services} from '../src/services.mjs';

const members={members:{arrayValue:{values:[{stringValue:'a'},{stringValue:'b'}]}}};
function make(){
 const sent=[],used=new Map();
 const service=new Services({}, {push:async message=>{sent.push(message);return true;}});
 service.store={
  get:async path=>path==='couples/pair'?members:null,
  list:async path=>path==='chatAccounts/b/chatDevices'?[{token:{stringValue:'fcm-device-token-123456789'}}]:[],
  reserve:async(key,max)=>{used.set(key,(used.get(key)??0)+1);return used.get(key)<=max;},
 };
 return {service,sent};
}

test('a heart reaches the partner once per minute and only for own pair',async()=>{
 const {service,sent}=make(),body={sourceKey:'couple/pair',recipientUid:'b'};
 await service.heart(body,{uid:'a'});
 await assert.rejects(service.heart(body,{uid:'a'}),e=>e.status===429);
 await assert.rejects(service.heart(body,{uid:'stranger'}),e=>e.status===403);
 assert.equal(sent.length,1);
 assert.equal(sent[0].data.type,'heart');
 assert.equal(sent[0].data.color,'red');
});

test('a heart carries the chosen colour, unknown colours fall back to red',async()=>{
 for(const [color,expected] of [['black','black'],['purple','purple'],['toString','red']]){
  const {service,sent}=make();
  await service.heart({sourceKey:'couple/pair',recipientUid:'b',color},{uid:'a'});
  assert.equal(sent[0].data.color,expected);
 }
});

test('turn reminder carries no answer, goes once a day and skips who already answered',async()=>{
 const {service,sent}=make(),now=Date.parse('2026-12-26T10:00:00Z');
 const answer={coupleId:'pair',date:'2026-12-26',uids:['a']};
 await service.notifyAnswers([answer],{uid:'a'},now);
 await service.notifyAnswers([answer],{uid:'a'},now);
 assert.equal(sent.length,1);
 assert.deepEqual(Object.keys(sent[0].data).sort(),['eventId','recipientUid','type']);
 await service.notifyAnswers([{...answer,uids:['a','b'],date:'2026-12-27'}],{uid:'a'},now);
 await service.notifyAnswers([{...answer,date:'2026-12-01'}],{uid:'a'},now);
 assert.equal(sent.length,1);
});
