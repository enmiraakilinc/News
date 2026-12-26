// Sunucu kuralının otomatik sınamasıdır.
import test from 'node:test';
import assert from 'node:assert/strict';
import {authorizeWrite,Instant} from '../src/write_policy.mjs';
const now=Instant.parse('2026-10-24T18:00:00.123456789Z');
const source={
 'couples/pair':{members:['alice','bob'],secretCheck:'correct'},
 'chats/direct':{members:['alice','bob']},
 'chatProfiles/alice':{name:'Alice'},
 'chatProfiles/bob':{name:'Bob'},
};
const run=(path,a,b,options={})=>authorizeWrite({path,before:a,after:b,uid:'alice',now,
 read:async p=>source[p],readAfter:options.read??(async p=>source[p]),...options});
const denied=p=>assert.rejects(p,e=>e.status===403);
const message={sender:'alice',text:'hello',sentAt:now,openAt:now,readBy:['alice'],replyTo:null,scheduled:false};
const media={owner:'alice',chatId:'direct',coupleId:null,name:'movie.mp4',
 kind:'video',size:104857600,chunks:228,createdAt:now,ready:false};
const call={sourceKey:'chat/direct',sourceType:'chat',sourceId:'direct',caller:'alice',callee:'bob',
 state:'ringing',createdAt:now,offer:{type:'offer',sdp:'test'}};

test('default deny protects config and another personal account',async()=>{
 await denied(run('config/app_version',null,{code:99999}));
 await denied(run('chatAccounts/bob/contacts/alice',null,{alias:'Alice'}));
 await denied(run('chatProfiles/bob',null,{name:'Alice'}));
 await run('chatAccounts/alice/contacts/bob',null,{alias:'Bob',avatarEmoji:'🌻'});
 await run('chatAccounts/alice/contacts/bob',{alias:'Bob'},null);
 await run('chatAccounts/bob/contacts/direct',{alias:'Alice'},null);
 await denied(run('chatAccounts/bob/contacts/other',{alias:'Alice'},null));
 await run('chats/direct',{group:false,members:['alice','bob']},null);
 await denied(run('chats/direct',{group:true,members:['alice','bob','cara']},null));
});
test('chat notification device tokens are scoped to their owner',async()=>{
 const token={token:'fcm-device-token-123456789',updatedAt:now};
 await run('chatAccounts/alice/chatDevices/'+'a'.repeat(32),null,token);
 await denied(run('chatAccounts/bob/chatDevices/'+'a'.repeat(32),null,token));
 await denied(run('chatAccounts/alice/chatDevices/'+'invalid',null,token));
 await denied(run('chatAccounts/alice/chatDevices/'+'a'.repeat(32),null,{...token,extra:true}));
});
test('removed game leagues reject writes',async()=>{
 await denied(run('gameLeagues/2026-Q2/games/block_blast/entries/alice',null,{uid:'alice',displayName:'Alice',score:40,updatedAt:now}));
});
test('chat membership never grants access to another couple',async()=>{
 await run('couples/pair/letters/a',null,{cipher:'encrypted'});
 await denied(run('couples/pair/letters/a',null,{cipher:'encrypted'},{uid:'outsider'}));
 await denied(run('couples/unknown/letters/a',null,{cipher:'encrypted'}));
});
test('couple joining needs the correct proof and preserves old members',async()=>{
 const a=source['couples/pair'];
 await run('couples/pair',a,{...a,members:[...a.members,'charlie'],joinProof:'correct'},{uid:'charlie'});
 await denied(run('couples/pair',a,{...a,members:[...a.members,'charlie'],joinProof:'wrong'},{uid:'charlie'}));
 await denied(run('couples/pair',a,{...a,members:['charlie'],joinProof:'correct'},{uid:'charlie'}));
});
test('both partners can change the shared start date, outsiders cannot',async()=>{
 const a=source['couples/pair'],set={...a,togetherStart:'2024-02-14'};
 for(const uid of ['alice','bob'])await run('couples/pair',a,set,{uid});
 await run('couples/pair',set,{...set,togetherStart:'2023-01-01'},{uid:'bob'});
 await denied(run('couples/pair',a,set,{uid:'outsider'}));
});
test('message create uses authenticated identity and server timestamp',async()=>{
 await run('chats/direct/messages/a',null,message);
 await denied(run('chats/direct/messages/a',null,{...message,sender:'bob'}));
 await denied(run('chats/direct/messages/a',null,{...message,sentAt:now.add(-1)}));
 await denied(run('chats/direct/messages/a',null,{...message,openAt:now.add(1)}));
});
test('typing indicators are scoped to a chat member and its own document',async()=>{
 const typing={typing:true,updatedAt:now};
 await run('chats/direct/typing/alice',null,typing);
 await run('chats/direct/typing/alice',typing,{typing:false,updatedAt:now});
 await denied(run('chats/direct/typing/bob',null,typing));
 await denied(run('chats/direct/typing/alice',null,typing,{uid:'mallory'}));
 await denied(run('chats/direct/typing/alice',null,{...typing,extra:'leak'}));
 await denied(run('chats/direct/typing/alice',null,{...typing,updatedAt:now.add(-1)}));
 await denied(run('chats/direct/typing/bob',typing,null));
});
test('both chat members can send a message to each other',async()=>{
 const fromBob={...message,sender:'bob',readBy:['bob']};
 await run('chats/direct/messages/a',null,message);
 await run('chats/direct/messages/b',null,fromBob,{uid:'bob'});
 await denied(run('chats/direct/messages/b',null,fromBob));
});
test('either chat member can clear messages, but outsiders cannot delete them',async()=>{
 await run('chats/direct/messages/a',message,null);
 await run('chats/direct/messages/a',{...message,sender:'bob'},null,{uid:'bob'});
 await denied(run('chats/direct/messages/a',message,null,{uid:'mallory'}));
});
test('future messages cannot be edited or reacted to early',async()=>{
 const a={...message,scheduled:true,openAt:now.add(60000)};
 await denied(run('chats/direct/messages/a',a,{...a,text:'edited',editedAt:now}));
 await denied(run('chats/direct/messages/a',a,{...a,reactions:{alice:'👍'}}));
});
test('message updates cannot forge another sender or reaction',async()=>{
 await run('chats/direct/messages/a',message,{...message,text:'edited',editedAt:now});
 await denied(run('chats/direct/messages/a',message,{...message,sender:'bob',editedAt:now}));
 await denied(run('chats/direct/messages/a',message,{...message,text:'edited',editedAt:now},{uid:'bob'}));
 await run('chats/direct/messages/a',message,{...message,reactions:{alice:'🌷'}});
 await denied(run('chats/direct/messages/a',message,{...message,reactions:{bob:'🌷'}}));
 await run('chats/direct/messages/a',message,{...message,readBy:['alice','bob']},{uid:'bob'});
 await denied(run('chats/direct/messages/a',message,{...message,readBy:['alice','mallory']},{uid:'bob'}));
 await run('chats/direct/messages/a',message,{...message,readBy:['alice','bob'],readAt:{bob:now}},{uid:'bob'});
 await run('chats/direct/messages/a',message,{...message,deliveredAt:{bob:now}},{uid:'bob'});
 await denied(run('chats/direct/messages/a',message,{...message,deliveredAt:{alice:now}},{uid:'bob'}));
 await denied(run('chats/direct/messages/a',message,{...message,readAt:{bob:now}},{uid:'bob'}));
});
test('a member can hide a message only for their own account',async()=>{
 const incoming={...message,sender:'bob'};
 await run('chats/direct/messages/a',incoming,{...incoming,hiddenFor:['alice']});
 await run('chats/direct/messages/a',
  {...incoming,hiddenFor:['charlie']},{...incoming,hiddenFor:['charlie','alice']});
 await denied(run('chats/direct/messages/a',incoming,{...incoming,hiddenFor:['bob']}));
 await run('chats/direct/messages/a',message,{...message,hiddenFor:['alice']});
 await denied(run('chats/direct/messages/a',message,{...message,hiddenFor:['bob']}));
 await denied(run('chats/direct/messages/a',incoming,{...incoming,text:'changed',hiddenFor:['alice']}));
 await denied(run('chats/direct/messages/a',incoming,{...incoming,hiddenFor:['alice','alice']}));
});
test('direct chat creation checks the consumed invite in the same batch',async()=>{
 const invite={owner:'bob',name:'Bob',usedBy:'alice',createdAt:now,expiresAt:now.add(3600000)};
 const b={group:false,title:'',members:['alice','bob'],names:{alice:'Alice',bob:'Bob'},
  createdBy:'alice',updatedAt:now,inviteCode:'12345678'};
 await run('chats/new',null,b,{readAfter:async p=>p==='chatInvites/12345678'?invite:source[p]});
 await denied(run('chats/new',null,b,{readAfter:async p=>p==='chatInvites/12345678'?{...invite,usedBy:'mallory'}:source[p]}));
 await denied(run('chats/new',null,b,{readAfter:async p=>p==='chatInvites/12345678'?{...invite,createdAt:now.add(-3600001)}:source[p]}));
});
test('video keeps 100 MiB and chunks remain bounded to the source owner',async()=>{
 await run('chatMedia/a',null,media);
 await denied(run('chatMedia/a',null,{...media,size:104857601}));
 // Tum ek turleri 100 MB'a kadar.
 for(const kind of ['audio','file','photo'])await run('chatMedia/a',null,{...media,kind,name:'kayit'});
 await denied(run('chatMedia/a',null,{...media,kind:'audio',size:104857601,chunks:228}));
 await denied(run('chatMedia/a',null,{...media,kind:'photo',size:104857601,chunks:228}));
 await denied(run('chatMedia/a',null,{...media,chunks:227}));
 const read=async p=>p==='chatMedia/a'?media:source[p];
 await run('chatMedia/a/chunks/227',null,{bytes:Buffer.from([1,2])},{read});
 await denied(run('chatMedia/a/chunks/228',null,{bytes:Buffer.from([1,2])},{read}));
 await denied(run('chatMedia/a/chunks/0',null,{bytes:Buffer.from([1,2])},{read,uid:'bob'}));
 await denied(run('chatMedia/a/chunks/0',null,{bytes:Buffer.alloc(460817)},{read}));
});
test('encrypted media requires its IV; expired media cannot receive new chunks',async()=>{
 const encrypted={...media,chatId:null,coupleId:'pair'};
 await denied(run('chatMedia/a/chunks/0',null,{bytes:Buffer.from([1])},
  {read:async p=>p==='chatMedia/a'?encrypted:source[p]}));
 await run('chatMedia/a/chunks/0',null,{bytes:Buffer.from([1]),iv:Buffer.alloc(16)},
  {read:async p=>p==='chatMedia/a'?encrypted:source[p]});
 await denied(run('chatMedia/a/chunks/0',null,{bytes:Buffer.from([1])},
  {read:async p=>p==='chatMedia/a'?{...media,createdAt:now.add(-172800000)}:source[p]}));
});
test('accepted calls permit later ICE candidates without a 15 minute cutoff',async()=>{
 await run('voiceCalls/a',null,call);
 await denied(run('voiceCalls/a',null,call,{uid:'bob'}));
 const active={...call,state:'accepted',createdAt:now.add(-7200000)};
 const candidate={owner:'alice',candidate:'candidate',sdpMid:null,sdpMLineIndex:0};
 await run('voiceCalls/a/candidates/b',null,candidate,
  {read:async p=>p==='voiceCalls/a'?active:source[p]});
 await denied(run('voiceCalls/a/candidates/b',null,{...candidate,owner:'bob'},
  {read:async p=>p==='voiceCalls/a'?active:source[p]}));
 await denied(run('voiceCalls/a/candidates/b',null,candidate,
  {read:async p=>p==='voiceCalls/a'?{...active,state:'ringing'}:source[p]}));
 const ended={...active,state:'ended',endReason:'rejected',endedAt:now};
 await run('voiceCalls/a',active,ended);
 await denied(run('voiceCalls/a',active,{...ended,endReason:'unsupported'}));
});
test('download approval belongs to the sender and is bound to the media',async()=>{
 const active={...media,ready:true};
 const request={mediaId:'a',ownerUid:'alice',requesterUid:'bob',sourceKey:'chat/direct',
  status:'pending',requestedAt:now,expiresAt:now.add(172800000)};
 const read=async p=>p==='chatMedia/a'?active:source[p];
 await run('mediaDownloadRequests/a_bob',null,request,{uid:'bob',read});
 await run('mediaDownloadRequests/a_bob',request,{...request,status:'approved',decidedAt:now},{read});
 await denied(run('mediaDownloadRequests/a_bob',request,{...request,status:'approved',decidedAt:now},{uid:'bob',read}));
});
test('account alias cannot claim another UID or email',async()=>{
 const email='0123456789abcdef0123456789abcdef@accounts.neural.invalid';
 const readAfter=async p=>p==='accountLoginCodes/alice'?{code:'123456789012'}:source[p];
 await run('accountCodeAliases/123456789012',null,{owner:'alice',email},{email,readAfter});
 await denied(run('accountCodeAliases/123456789012',null,{owner:'bob',email},{email,readAfter}));
 await denied(run('accountCodeAliases/123456789012',null,{owner:'alice',email:'other@example.com'},{email,readAfter}));
 const named=async p=>p==='accountLoginNames/alice'?{name:'melek'}:p==='accountLoginEmails/alice'?{email:'melek@example.com'}:source[p];
 await run('accountUsernames/melek',null,{owner:'alice',email},{email,readAfter:named});
 await run('accountLoginNames/alice',null,{name:'melek'},{email,readAfter:async p=>p==='accountUsernames/melek'?{owner:'alice',email}:source[p]});
 await denied(run('accountUsernames/melek',null,{owner:'bob',email},{uid:'bob',email,readAfter:named}));
 await run('accountEmailAliases/melek@example.com',null,{owner:'alice',email},{email,readAfter:named});
 await denied(run('accountEmailAliases/melek@accounts.neural.invalid',null,{owner:'alice',email},{email,readAfter:named}));
});
test('login email changes only for its owner and closes the old address',async()=>{
 const email='0123456789abcdef0123456789abcdef@accounts.neural.invalid';
 const alias={owner:'alice',email},index={email:'new@example.com'};
 const docs={'accountLoginEmails/alice':{email:'old@example.com'},'accountEmailAliases/old@example.com':alias};
 const read=async p=>docs[p];
 const after={'accountLoginEmails/alice':index,'accountEmailAliases/new@example.com':alias,'accountEmailAliases/old@example.com':null};
 const readAfter=async p=>p in after?after[p]:docs[p];
 const options={email,read,readAfter};
 await run('accountEmailAliases/new@example.com',null,alias,options);
 await run('accountLoginEmails/alice',docs['accountLoginEmails/alice'],index,options);
 await run('accountEmailAliases/old@example.com',alias,null,options);
 // Eski adres silinmeden yenisi eklenemez.
 const keep={email,read,readAfter:async p=>p==='accountEmailAliases/old@example.com'?alias:readAfter(p)};
 await denied(run('accountEmailAliases/new@example.com',null,alias,keep));
 await denied(run('accountLoginEmails/alice',docs['accountLoginEmails/alice'],index,keep));
 // Başkası silemez; başkasının adresi alınamaz.
 await denied(run('accountEmailAliases/old@example.com',alias,null,{...options,uid:'bob'}));
 await denied(run('accountEmailAliases/new@example.com',{owner:'bob',email},alias,options));
});
test('username changes only for its owner and releases the old name',async()=>{
 const email='0123456789abcdef0123456789abcdef@accounts.neural.invalid';
 const alias={owner:'alice',email},index={name:'yeni_ad'};
 const docs={'accountLoginNames/alice':{name:'eski_ad'},'accountUsernames/eski_ad':alias};
 const read=async p=>docs[p];
 const after={'accountLoginNames/alice':index,'accountUsernames/yeni_ad':alias,'accountUsernames/eski_ad':null};
 const readAfter=async p=>p in after?after[p]:docs[p];
 const options={email,read,readAfter};
 await run('accountUsernames/yeni_ad',null,alias,options);
 await run('accountLoginNames/alice',docs['accountLoginNames/alice'],index,options);
 await run('accountUsernames/eski_ad',alias,null,options);
 // Eski ad bırakılmadan yenisi alınamaz.
 const keep={email,read,readAfter:async p=>p==='accountUsernames/eski_ad'?alias:readAfter(p)};
 await denied(run('accountUsernames/yeni_ad',null,alias,keep));
 await denied(run('accountLoginNames/alice',docs['accountLoginNames/alice'],index,keep));
 // Kullanılan ad tek başına silinemez; başkası silemez, başkasının adı alınamaz.
 await denied(run('accountUsernames/eski_ad',alias,null,{email,read}));
 await denied(run('accountUsernames/eski_ad',alias,null,{...options,uid:'bob'}));
 await denied(run('accountUsernames/yeni_ad',{owner:'bob',email},alias,options));
 await denied(run('accountLoginNames/alice',docs['accountLoginNames/alice'],index,
  {...options,readAfter:async p=>p==='accountUsernames/yeni_ad'?{owner:'bob',email}:readAfter(p)}));
 await denied(run('accountLoginNames/alice',docs['accountLoginNames/alice'],index,{...options,uid:'bob'}));
});
test('timestamp comparisons keep nanoseconds and fail closed on missing bounds',async()=>{
 const a=Instant.parse('2026-10-24T18:00:00.123456788Z');
 await denied(run('chats/direct/messages/a',null,{...message,sentAt:a}));
});

test('only the sender can extend active media repeatedly without changing its contents',async()=>{
 const active={...media,ready:true},week={...active,expiresAt:now.add(7*86400000)};
 await run('chatMedia/a',active,week);
 await run('chatMedia/a',week,{...week,expiresAt:now.add(365*86400000)});
 await denied(run('chatMedia/a',active,week,{uid:'bob'}));
 await denied(run('chatMedia/a',active,{...week,owner:'bob'}));
 await denied(run('chatMedia/a',week,{...week,expiresAt:now.add(3*86400000)}));
 await denied(run('chatMedia/a',{...active,createdAt:now.add(-3*86400000)},week));
 await denied(run('chatMedia/a',media,{...media,expiresAt:now.add(7*86400000)}));
});

test('a member may only ask to extend the current expiry of someone else\'s media',async()=>{
 const active={...media,ready:true},asked={...active,extendRequestedFor:now.add(172800000)};
 await run('chatMedia/a',active,asked,{uid:'bob'});
 await denied(run('chatMedia/a',active,asked));
 await denied(run('chatMedia/a',active,asked,{uid:'cara'}));
 await denied(run('chatMedia/a',active,{...active,extendRequestedFor:now.add(7*86400000)},{uid:'bob'}));
 await denied(run('chatMedia/a',active,{...asked,expiresAt:now.add(7*86400000)},{uid:'bob'}));
});

test('old automatic cleanup cannot delete active extended media, explicit sender delete still works',async()=>{
 const active={...media,ready:true,createdAt:now.add(-3*86400000),expiresAt:now.add(7*86400000)};
 const read=async p=>p==='chatMedia/a'?active:source[p];
 await denied(run('chatMedia/a',active,null,{read}));
 await denied(run('chatMedia/a/chunks/0',{bytes:Buffer.from([1])},null,{read}));
 await denied(run('chatMedia/a/chunks/0',{bytes:Buffer.from([1])},null,{uid:'bob',read}));
 const marked={...active,deleteRequestedAt:now};
 await run('chatMedia/a',active,marked);
 await run('chatMedia/a',marked,null,{read:async p=>p==='chatMedia/a'?marked:source[p]});
 await run('chatMedia/a/chunks/0',{bytes:Buffer.from([1])},null,{read:async p=>p==='chatMedia/a'?marked:source[p]});
});

test('extended download consent uses the new expiry and preserves approval',async()=>{
 const active={...media,ready:true,expiresAt:now.add(30*86400000)};
 const read=async p=>p==='chatMedia/a'?active:source[p];
 const request={mediaId:'a',ownerUid:'alice',requesterUid:'bob',sourceKey:'chat/direct',status:'pending',requestedAt:now,expiresAt:active.expiresAt};
 await run('mediaDownloadRequests/a_bob',null,request,{uid:'bob',read});
 const approved={...request,status:'approved',expiresAt:now.add(172800000)};
 await run('mediaDownloadRequests/a_bob',approved,{...approved,expiresAt:active.expiresAt},{read});
 await denied(run('mediaDownloadRequests/a_bob',approved,{...approved,expiresAt:active.expiresAt},{uid:'bob',read}));
});

test('last seen is owner-controlled, opt-in and timestamp-bound',async()=>{
 const p='chatAccounts/alice/presence/status',active={enabled:true,online:true,lastSeenAt:now};
 await run(p,null,active);
 await run(p,active,{enabled:false,online:false});
 await run(p,active,{...active,online:false,lastSeenAt:now});
 await denied(run(p,null,active,{uid:'bob'}));
 await denied(run(p,active,{...active,lastSeenAt:now.add(-1000)}));
 await denied(run(p,{enabled:false,online:false},{enabled:false,online:true,lastSeenAt:now}));
 await denied(run(p,{enabled:false,online:false},{enabled:false,online:false,lastSeenAt:now}));
});
test('only the owner can grant last-seen visibility to named peers',async()=>{
 const p='chatAccounts/alice/personalConfig/presence';
 await run(p,null,{peers:['bob']});
 await denied(run(p,null,{peers:['bob']},{uid:'bob'}));
 await denied(run(p,null,{peers:['bob','bob']}));
 await denied(run(p,null,{peers:['invalid/uid']}));
});

test('downloadable flag, unlimited expiry and one-time download permission',async()=>{
 const ready={...media,ready:true};
 await run('chatMedia/a',null,{...media,downloadable:false});
 await denied(run('chatMedia/a',null,{...media,downloadable:true}));
 await denied(run('chatMedia/a',null,{...media,kind:'file',downloadable:false}));
 // Sinirsiz sure: uzak bir tarihe uzatma kabul edilir, indirilemez icerikte de.
 const forever=Instant.parse('9999-12-31T00:00:00Z');
 await run('chatMedia/a',ready,{...ready,expiresAt:forever});
 await run('chatMedia/a',{...ready,downloadable:false},{...ready,downloadable:false,expiresAt:forever});
 const as=(m)=>({uid:'bob',read:async p=>p==='chatMedia/a'?m:source[p]});
 const request={mediaId:'a',ownerUid:'alice',requesterUid:'bob',sourceKey:'chat/direct',status:'pending',
  requestedAt:now,expiresAt:now.add(172800000-123)};
 const fresh={...ready,createdAt:now.add(-123)};
 await run('mediaDownloadRequests/a_bob',null,request,as(fresh));
 await denied(run('mediaDownloadRequests/a_bob',null,request,as({...fresh,downloadable:false})));
 for(const status of ['used','declined'])
  await run('mediaDownloadRequests/a_bob',{...request,status,usedAt:now},request,as(fresh));
 await denied(run('mediaDownloadRequests/a_bob',{...request,status:'approved'},request,as(fresh)));
 await denied(run('mediaDownloadRequests/a_bob',{...request,status:'used'},request,as({...fresh,downloadable:false})));
});

test('news send: each member owns their permission, signal only when the peer allowed',async()=>{
 const chat={group:false,members:['alice','bob'],updatedAt:now};
 await run('chats/direct',chat,{...chat,newsSendAllow:{alice:true}});
 await denied(run('chats/direct',chat,{...chat,newsSendAllow:{bob:true}}));
 await denied(run('chats/direct',chat,{...chat,newsSendAllow:{alice:'yes'}}));
 await denied(run('chats/direct',{...chat,newsSendAllow:{bob:false}},{...chat,newsSendAllow:{alice:true,bob:true}}));
 // Bob izin vermediyse sinyal reddedilir.
 await denied(run('chats/direct',chat,{...chat,newsSend:{bob:now}}));
 await denied(run('chats/direct',{...chat,newsSendAllow:{bob:false}},{...chat,newsSendAllow:{bob:false},newsSend:{bob:now}}));
 const allowed={...chat,newsSendAllow:{bob:true}};
 await run('chats/direct',allowed,{...allowed,newsSend:{bob:now}});
 // Kendine, yabanciya veya eski tarihle gonderilemez; gruplarda yok.
 await denied(run('chats/direct',{...allowed,newsSendAllow:{alice:true,bob:true}},{...allowed,newsSendAllow:{alice:true,bob:true},newsSend:{alice:now}}));
 await denied(run('chats/direct',{...allowed,newsSendAllow:{cara:true}},{...allowed,newsSendAllow:{cara:true},newsSend:{cara:now}}));
 await denied(run('chats/direct',allowed,{...allowed,newsSend:{bob:now.add(-60000)}}));
 const group={group:true,members:['alice','bob','cara'],newsSendAllow:{bob:true}};
 await denied(run('chats/direct',group,{...group,newsSend:{bob:now}}));
 await denied(run('chats/direct',{...chat,group:true},{...chat,group:true,newsSendAllow:{alice:true}}));
});

test('block list is private and stops new direct chats and groups',async()=>{
 const list='chatAccounts/alice/personalConfig/blocked';
 await run(list,null,{peers:['bob']});
 await run(list,{peers:['bob']},{peers:[]});
 await denied(run(list,null,{peers:['alice']}));
 await denied(run(list,null,{peers:['bob','bob']}));
 await denied(run('chatAccounts/bob/personalConfig/blocked',null,{peers:['cara']}));
 const chat={group:false,title:'',members:['bob','alice'],names:{bob:'Bob',alice:'Alice'},createdBy:'alice',updatedAt:now,inviteCode:'12345678'};
 const group={group:true,title:'Grup',members:['alice','bob','cara'],names:{alice:'Alice',bob:'Bob',cara:'Cara'},createdBy:'alice',updatedAt:now};
 const invite={usedBy:'alice',createdAt:now,owner:'bob',name:'Bob'};
 const directs={'chats/direct_alice_bob':{group:false,members:['bob','alice']},
  'chats/direct_alice_cara':{group:false,members:['alice','cara']}};
 const create=(path,doc,blocked)=>authorizeWrite({path,before:null,after:doc,uid:'alice',now,
  read:async p=>p in blocked?{peers:blocked[p]}:directs[p]??source[p],
  readAfter:async p=>p.startsWith('chatInvites/')?invite:source[p]});
 await create('chats/new',chat,{});
 await create('chats/new',group,{});
 for(const blocked of [{'chatAccounts/bob/personalConfig/blocked':['alice']},{[list]:['bob']}]){
  await denied(create('chats/new',chat,blocked));
  await denied(create('chats/new',group,blocked));
 }
});

test('a group only takes people the creator has a direct chat with',async()=>{
 const group={group:true,title:'Grup',members:['alice','bob','cara'],names:{alice:'Alice',bob:'Bob',cara:'Cara'},createdBy:'alice',updatedAt:now};
 const create=chats=>run('chats/new',null,group,{read:async p=>chats[p]??source[p]});
 const bob={'chats/direct_alice_bob':{group:false,members:['alice','bob']}};
 await create({...bob,'chats/direct_alice_cara':{group:false,members:['cara','alice']}});
 await denied(create(bob));
 await denied(create({...bob,'chats/direct_alice_cara':{group:true,members:['alice','cara']}}));
 await denied(create({...bob,'chats/direct_alice_cara':{group:false,members:['alice','mallory']}}));
});

test('a block stops new content in the direct chat from both sides',async()=>{
 for(const [owner,other] of [['alice','bob'],['bob','alice']]){
  const read=async p=>p===`chatAccounts/${owner}/personalConfig/blocked`?{peers:[other]}:source[p];
  await denied(run('chats/direct/messages/a',null,message,{read}));
  await denied(run('chats/direct/messages/a',message,{...message,text:'edited',editedAt:now},{read}));
  await denied(run('chats/direct/messages/a',message,{...message,reactions:{alice:'🌷'}},{read}));
  await denied(run('chats/direct/typing/alice',null,{typing:true,updatedAt:now},{read}));
  await denied(run('voiceCalls/a',null,call,{read}));
  await denied(run('chatMedia/a',null,media,{read}));
  await run('chats/direct/messages/a',message,null,{read});
 }
});

test('course files keep only the offered durations and cannot be future dated',async()=>{
 const path='couples/pair/courses/c/entries/e',entry={owner:'alice',cipher:'x',createdAt:now};
 for(const keepDays of [0,7,30])await run(path,null,{...entry,keepDays});
 await denied(run(path,null,{...entry,keepDays:365}));
 await denied(run(path,null,{...entry,keepDays:'0'}));
 await denied(run(path,entry,{...entry,createdAt:now.add(86400000)}));
});
