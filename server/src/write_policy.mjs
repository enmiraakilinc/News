// Hangi belgenin kim tarafından yazılabileceğini belirler.
import {isDeepStrictEqual as equal} from 'node:util';
import {ApiError,docPath} from './access.mjs';

export class Instant {
 constructor(nanos){this.nanos=BigInt(nanos);Object.freeze(this);}
 static parse(text){
  const m=/^(.+?)(?:\.(\d{1,9}))?Z$/.exec(text);
  if(!m)throw new ApiError(400,'invalid-argument','Tarih okunamadı.');
  const ms=Date.parse(m[1]+'Z');
  if(!Number.isFinite(ms))throw new ApiError(400,'invalid-argument','Tarih okunamadı.');
  return new Instant(BigInt(ms)*1000000n+BigInt((m[2]??'').padEnd(9,'0')));
 }
 add(ms){return new Instant(this.nanos+BigInt(ms)*1000000n);}
}
const only=(d,keys)=>d&&Object.keys(d).every(k=>keys.includes(k));
const changed=(a,b)=>[...new Set([...Object.keys(a??{}),...Object.keys(b??{})])].filter(k=>!equal(a?.[k],b?.[k]));
const changes=(a,b,keys)=>changed(a,b).every(k=>keys.includes(k));
const str=(v,min,max)=>typeof v==='string'&&[...v].length>=min&&[...v].length<=max;
const integer=(v,min,max)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
const list=(v)=>Array.isArray(v);
const map=(v)=>v!==null&&typeof v==='object'&&!Array.isArray(v)&&!(v instanceof Instant)&&!Buffer.isBuffer(v);
const has=(v,u)=>list(v)&&v.includes(u);
const at=(v,t)=>v instanceof Instant&&t instanceof Instant&&v.nanos===t.nanos;
const before=(v,t)=>v instanceof Instant&&t instanceof Instant&&v.nanos<t.nanos;
const expired=(d,now,ms=172800000)=>d?.createdAt instanceof Instant&&now.nanos>=d.createdAt.add(ms).nanos;
const mediaExpiry=d=>d?.expiresAt instanceof Instant?d.expiresAt:d?.createdAt?.add(172800000);
const mediaExpired=(d,now)=>!(mediaExpiry(d) instanceof Instant)||!before(now,mediaExpiry(d));
// Old clients clean up by createdAt. Extended files require a fresh explicit
// deletion marker while active, even when the caller is their owner.
const mediaRemoval=(d,uid,now)=>mediaExpired(d,now)||d?.owner===uid&&(
 !(d.expiresAt instanceof Instant)||d.deleteRequestedAt instanceof Instant
 &&!before(now,d.deleteRequestedAt)&&before(now,d.deleteRequestedAt.add(120000)));
const validSource=v=>typeof v==='string'&&/^(chat|couple)\/[A-Za-z0-9_-]{1,200}$/.test(v);
const id=v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,200}$/.test(v);
const activeInvite=(d,now)=>d&&(d.createdAt instanceof Instant?before(now,d.createdAt.add(3600000)):before(now,d.expiresAt));
const image=d=>str(d?.avatarEmoji??d?.emoji??'',0,64)&&str(d?.avatarPhoto??d?.photo??'',0,32768)
 &&!((d?.avatarEmoji??d?.emoji??'')&&(d?.avatarPhoto??d?.photo??''));
const description=(v,type)=>only(v,['type','sdp'])&&v.type===type&&str(v.sdp,1,50000);

/** Port of firestore.rules. Default deny; read callbacks never escape to clients.
 * before is the pre-transaction document; readAfter sees the whole atomic batch.
 * Dates use exact nanoseconds so security comparisons do not lose precision.
 */
export async function authorizeWrite({path,before:a,after:b,uid,email,now,read,readAfter=read}){
 docPath(path);
 if(!uid||!(now instanceof Instant))throw new ApiError(401,'unauthenticated','Oturumunu yeniden aç.');
 const p=path.split('/'),create=!a&&!!b,remove=!b,update=!!a&&!!b;
 const member=async(kind,key)=>has((await read(kind+'/'+key))?.members,uid);
 const mediaMember=async d=>!!d&&(typeof d.chatId==='string'&&await member('chats',d.chatId)
   ||typeof d.coupleId==='string'&&await member('couples',d.coupleId));
 const voice=async d=>{
  if(!d||!['chat','couple'].includes(d.sourceType)||!id(d.sourceId)||d.sourceKey!==d.sourceType+'/'+d.sourceId
     ||![d.caller,d.callee].includes(uid)||d.caller===d.callee)return false;
  const source=await read((d.sourceType==='chat'?'chats':'couples')+'/'+d.sourceId);
  if(!source)return true;
  return source.members?.length>=2&&(d.sourceType==='couple'||source.members.length===2)&&has(source.members,d.caller)&&has(source.members,d.callee);
 };
 const allow=()=>{
  return true;
 };
 const deny=()=>{throw new ApiError(403,'permission-denied','Bu işlem için erişim iznin yok.');};
 // Engel iki yönlüdür: hangi taraf engellediyse birbirlerine ulaşamazlar.
 const blocks=async(owner,other)=>has((await read('chatAccounts/'+owner+'/personalConfig/blocked'))?.peers,other);
 const blocked=async(x,y)=>await blocks(x,y)||await blocks(y,x);
 const blockedChat=async chatId=>{
  const chat=await read('chats/'+chatId);
  if(!chat||chat.group===true||chat.members?.length!==2)return false;
  return blocked(uid,chat.members.find(u=>u!==uid));
 };
 if(p[0]==='couples'){
  // Ders dosyası: süre yalnızca 1 hafta, 1 ay veya süresiz; ileri tarihli kayıtla uzatılamaz.
  if(p.length===6&&p[2]==='courses'&&p[4]==='entries'&&b
     &&(Object.hasOwn(b,'keepDays')&&![0,7,30].includes(b.keepDays)
       ||!equal(a?.createdAt,b.createdAt)&&before(now,b.createdAt)))return deny();
  if(p.length>2)return await member('couples',p[1])?allow():deny();
  if(create)return has(b.members,uid)?allow():deny();
  if(remove)return has(a?.members,uid)?allow():deny();
  if(update){
   if(has(a.members,uid)&&(!changed(a,b).includes('joinProof')||b.joinProof===a.secretCheck))return allow();
   if(changes(a,b,['members','joinProof'])&&typeof a.secretCheck==='string'&&b.joinProof===a.secretCheck
      &&has(b.members,uid)&&list(a.members)&&a.members.every(u=>has(b.members,u))
      &&b.members.every(u=>a.members.includes(u)||u===uid)&&b.secretCheck===a.secretCheck)return allow();
  }
  return deny();
 }
 if(p[0]==='invites'&&p.length===2)return create||remove?allow():deny();
 if(p[0]==='chatAccounts'&&p.length===4&&p[2]==='personalConfig'&&p[3]==='presence'){
  return p[1]===uid&&(remove||only(b,['peers'])&&list(b.peers)&&b.peers.length<=500&&b.peers.every(id)&&new Set(b.peers).size===b.peers.length)?allow():deny();
 }
 if(p[0]==='chatAccounts'&&p.length===4&&p[2]==='personalConfig'&&p[3]==='blocked'){
  return p[1]===uid&&b&&only(b,['peers'])&&list(b.peers)&&b.peers.length<=500&&b.peers.every(id)&&new Set(b.peers).size===b.peers.length&&!b.peers.includes(uid)?allow():deny();
 }
 if(p[0]==='chatAccounts'&&p.length===4&&p[2]==='presence'){
  const validGame=!Object.hasOwn(b??{},'game')||b.game===null
   ||['Sudoku','15 Taş','Block Blast'].includes(b.game);
  return p[1]===uid&&p[3]==='status'&&(remove||only(b,['enabled','online','lastSeenAt','game'])
    &&validGame&&(b.enabled===false&&b.online===false&&!Object.hasOwn(b,'lastSeenAt')
      ||b.enabled===true&&typeof b.online==='boolean'&&at(b.lastSeenAt,now)))?allow():deny();
 }
 if(p[0]==='chatAccounts'&&p[1]===uid&&['personalData','personalFiles','personalConfig'].includes(p[2])){
  if(p.length===4){
   if(remove)return p[2]!=='personalConfig'?allow():deny();
   if(p[2]==='personalConfig')return create&&p[3]==='sync'&&only(b,['secret','createdAt'])&&/^[a-f0-9]{64}$/.test(b.secret??'')&&at(b.createdAt,now)?allow():deny();
   if(p[2]==='personalData')return only(b,['kind','cipher','updatedAt'])&&['news','courseFolder','courseNote'].includes(b.kind)&&str(b.cipher,1,1000000)&&at(b.updatedAt,now)?allow():deny();
   return only(b,['size','count','ready','sha256','createdAt','expiresAt'])&&integer(b.size,1,104857600)&&integer(b.count,1,228)&&typeof b.ready==='boolean'&&/^[a-f0-9]{64}$/.test(b.sha256??'')&&b.createdAt instanceof Instant&&(!b.expiresAt||b.expiresAt instanceof Instant)?allow():deny();
  }
  if(p.length===6&&p[2]==='personalFiles'&&p[4]==='chunks'){
   if(remove)return allow();
   const parent=await readAfter(p.slice(0,4).join('/'));
   return parent&&/^\d{1,3}$/.test(p[5])&&Number(p[5])<parent.count&&only(b,['bytes','iv'])&&Buffer.isBuffer(b.bytes)&&b.bytes.length<=460816&&Buffer.isBuffer(b.iv)&&b.iv.length===16?allow():deny();
  }
  return deny();
 }
 if(p[0]==='chatAccounts'&&p.length===4&&p[2]==='contacts'&&!b&&p[1]!==uid){
  const chat=await read('chats/'+p[3]);
  return chat&&chat.group!==true&&Array.isArray(chat.members)&&chat.members.length===2&&chat.members.includes(uid)&&chat.members.includes(p[1])?allow():deny();
 }
 if(p[0]==='chatAccounts'&&p.length===4&&p[1]===uid){
  const kind=p[2],key=p[3];
  if(kind==='contacts'){
   if(!b)return allow();
   if(!only(b,['alias','hidden','avatarEmoji','avatarPhoto'])||!image(b))return deny();
   if('alias'in b&&!str(b.alias,1,60)||'hidden'in b&&typeof b.hidden!=='boolean')return deny();
   return allow();
  }
  if(!['starredMessages','callDevices','wakeDevices','wakePermissions','chatDevices'].includes(kind))return deny();
  if(remove)return allow();
  if(!b)return deny();
  if(kind==='starredMessages'&&/^[a-f0-9]{64}$/.test(key)&&only(b,['sourceKey','messageId','starredAt'])
    &&validSource(b.sourceKey)&&id(b.messageId)&&at(b.starredAt,now))return allow();
  if(['callDevices','wakeDevices','chatDevices'].includes(kind)&&/^[a-f0-9]{32}$/.test(key)
    &&only(b,kind==='callDevices'?['token','enabled','updatedAt']:['token','updatedAt'])
    &&str(b.token,20,4096)&&(kind!=='callDevices'||typeof b.enabled==='boolean')&&at(b.updatedAt,now))return allow();
  if(kind==='wakePermissions'&&/^[a-f0-9]{64}$/.test(key)&&only(b,['sourceKey','enabled','volume','deviceId'])
    &&validSource(b.sourceKey)&&typeof b.enabled==='boolean'&&typeof b.volume==='number'&&b.volume>=0&&b.volume<=1
    &&/^[a-f0-9]{32}$/.test(b.deviceId??''))return allow();
  return deny();
 }
 if(p[0]==='chatProfiles'&&p.length===2){
  // photoHidden yalnızca yönetim işleminde değişir; sahibi aynen korumak zorunda.
  return b&&p[1]===uid&&only(b,['name','emoji','photo','photoHidden'])&&(a?.photoHidden??false)===(b.photoHidden??false)
    &&str(b.name,1,40)&&image(b)?allow():deny();
 }
 if(['chatContactLabels','coupleContactLabels'].includes(p[0])&&p.length===4&&p[2]==='names'&&p[3]===uid){
  if(!await member(p[0]==='chatContactLabels'?'chats':'couples',p[1]))return deny();
  return remove||b&&only(b,['label'])&&str(b.label,1,60)?allow():deny();
 }
 if(p[0]==='chatInvites'&&p.length===2){
  if(create){
   const profile=await read('chatProfiles/'+uid);
   if(/^[0-9]{8}$/.test(p[1])&&only(b,['owner','name','expiresAt','usedBy','createdAt'])&&b.owner===uid
     &&b.name===profile?.name&&b.usedBy===null
     &&(at(b.createdAt,now)&&b.expiresAt instanceof Instant
       ||!('createdAt'in b)&&before(now,b.expiresAt)&&!before(now.add(3900000),b.expiresAt)))return allow();
  }
  if(update&&a.owner!==uid&&a.usedBy===null&&activeInvite(a,now)&&changes(a,b,['usedBy'])&&b.usedBy===uid)return allow();
  if(remove&&(a?.owner===uid||a?.usedBy===uid))return allow();
  return deny();
 }
 if(p[0]==='chats'){
  if(p.length===2){
   if(remove&&a&&a.group!==true&&Array.isArray(a.members)&&a.members.length===2&&a.members.includes(uid))return allow();
   if(update&&await member('chats',p[1])&&changes(a,b,['updatedAt'])&&at(b.updatedAt,now))return allow();
   if(update&&await member('chats',p[1])&&changes(a,b,['lastReadAt'])&&map(b.lastReadAt)&&at(b.lastReadAt[uid],now)
      &&Object.keys(b.lastReadAt).length<=20
      &&Object.keys(b.lastReadAt).every(k=>k===uid||equal(b.lastReadAt[k],a?.lastReadAt?.[k])))return allow();
   // Sabit mesajlar: her uye sabitleyebilir/kaldirabilir, en fazla 3; yeni eklenen mesaj var olmali.
   if(update&&changes(a,b,['pins'])&&list(b.pins)&&b.pins.length<=3&&b.pins.every(id)
      &&new Set(b.pins).size===b.pins.length&&await member('chats',p[1])){
    const added=b.pins.filter(x=>!has(a.pins,x));
    if(added.length&&await blockedChat(p[1]))return deny();
    for(const x of added)if(!await read(path+'/messages/'+x))return deny();
    return allow();
   }
   // "Beni haberlere gonderebilir": birebir sohbette her uye yalnizca kendi iznini yazar.
   if(update&&a.group!==true&&await member('chats',p[1])&&changes(a,b,['newsSendAllow'])&&map(b.newsSendAllow)
      &&typeof b.newsSendAllow[uid]==='boolean'&&Object.keys(b.newsSendAllow).length<=2
      &&Object.keys(b.newsSendAllow).every(k=>k===uid||equal(b.newsSendAllow[k],a?.newsSendAllow?.[k])))return allow();
   // Haberlere gonderme sinyali: yalnizca karsi uyeye ve yalnizca o izin verdiyse.
   if(update&&a.group!==true&&changes(a,b,['newsSend'])&&map(b.newsSend)&&Object.keys(b.newsSend).length<=2
      &&await member('chats',p[1])&&!await blockedChat(p[1])){
    const keys=changed(a.newsSend??{},b.newsSend);
    if(keys.length===1&&keys[0]!==uid&&has(a.members,keys[0])&&a.newsSendAllow?.[keys[0]]===true
       &&at(b.newsSend[keys[0]],now))return allow();
    return deny();
   }
   if(!create||!only(b,['group','title','members','names','createdBy','updatedAt','inviteCode'])
     ||b.createdBy!==uid||!has(b.members,uid)||b.members.length<2||b.members.length>20
     ||new Set(b.members).size!==b.members.length||!b.members.every(u=>typeof u==='string')
     ||!map(b.names)||Object.keys(b.names).length!==b.members.length||!b.members.every(u=>Object.hasOwn(b.names,u))
     ||b.names[uid]!==(await read('chatProfiles/'+uid))?.name||!str(b.title,0,60)||!at(b.updatedAt,now))return deny();
   // Engel: iki taraftan biri digerini engellediyse ortak sohbet veya grup kurulamaz.
   for(const other of b.members)if(other!==uid&&await blocked(uid,other))return deny();
   if(b.group===true&&b.title.length>0&&b.members.length>=3){
    // Gruba yalnızca kurucunun birebir sohbeti olan kişiler eklenebilir.
    // Birebir sohbetin kimliği uygulamadaki directId ile aynıdır.
    for(const other of b.members){
     if(other===uid)continue;
     const direct=await read('chats/direct_'+[uid,other].sort().join('_'));
     if(direct?.group!==false||direct.members?.length!==2||!has(direct.members,uid)||!has(direct.members,other))return deny();
    }
    return allow();
   }
   if(b.group===false&&b.members.length===2&&typeof b.inviteCode==='string'){
    const invite=await readAfter('chatInvites/'+b.inviteCode);
    if(invite?.usedBy===uid&&activeInvite(invite,now)&&has(b.members,invite.owner)&&b.names[invite.owner]===invite.name)return allow();
   }
   return deny();
  }
  if(p.length===4&&p[2]==='typing'){
   if(!await member('chats',p[1]))return deny();
   if(remove)return p[3]===uid?allow():deny();
   return p[3]===uid&&only(b,['typing','updatedAt'])&&typeof b.typing==='boolean'
    &&at(b.updatedAt,now)&&!await blockedChat(p[1])?allow():deny();
  }
  if(p.length!==4||p[2]!=='messages'||!await member('chats',p[1]))return deny();
  // Engelde yeni içerik gitmez; silme, gizleme ve okundu bilgisi serbest kalır.
  if(b&&changed(a,b).some(k=>['text','sentAt','reactions'].includes(k))&&await blockedChat(p[1]))return deny();
  if(create&&only(b,['sender','text','sentAt','openAt','readBy','replyTo','scheduled'])&&b.sender===uid
    &&str(b.text,1,800000)&&at(b.sentAt,now)&&b.openAt instanceof Instant
    &&typeof(b.scheduled??true)==='boolean'&&((b.scheduled??true)||at(b.openAt,now))
    &&equal(b.readBy,[uid])&&(b.replyTo==null||typeof b.replyTo==='string'))return allow();
  if(remove&&a)return allow();
  const sameMessageRetry=update&&a.sender===uid&&b.sender===uid
    &&a.text===b.text&&(a.replyTo??null)===(b.replyTo??null)
    &&(a.scheduled??false)===false&&b.scheduled===false
    &&a.sentAt instanceof Instant&&a.openAt instanceof Instant
    &&at(b.sentAt,now)&&at(b.openAt,now)
    &&list(a.readBy)&&list(b.readBy)&&a.readBy.includes(uid)&&equal(a.readBy,b.readBy)
    &&changes(a,b,['sender','text','sentAt','openAt','readBy','replyTo','scheduled']);
  if(sameMessageRetry)return allow();
  if(update){
   const deliveredAt=b.deliveredAt?.[uid];
   const validDeliveredAt=deliveredAt instanceof Instant
      &&deliveredAt.nanos>=now.add(-2592000000).nanos
      &&deliveredAt.nanos<=now.add(120000).nanos;
   if(a.sender!==uid&&changes(a,b,['deliveredAt'])&&map(b.deliveredAt)
      &&a.deliveredAt?.[uid]==null&&validDeliveredAt&&Object.keys(b.deliveredAt).length<=20
      &&Object.keys(b.deliveredAt).every(k=>k===uid||equal(b.deliveredAt[k],a.deliveredAt?.[k])))return allow();
  }
  if(update&&a.openAt instanceof Instant&&!before(now,a.openAt)){
   const hiddenBefore=list(a.hiddenFor)?a.hiddenFor:[];
   const hiddenAfter=b.hiddenFor;
   if(changes(a,b,['hiddenFor'])&&list(hiddenAfter)
      &&new Set(hiddenAfter).size===hiddenAfter.length
      &&hiddenBefore.every(u=>hiddenAfter.includes(u))
      &&hiddenAfter.every(u=>hiddenBefore.includes(u)||u===uid))return allow();
   const readOk=list(a.readBy)&&list(b.readBy)&&a.readBy.every(u=>b.readBy.includes(u))
      &&b.readBy.every(u=>a.readBy.includes(u)||u===uid);
   const stamp=f=>map(b[f])&&at(b[f][uid],now)&&a[f]?.[uid]==null&&Object.keys(b[f]).length<=20
      &&Object.keys(b[f]).every(k=>k===uid||equal(b[f][k],a[f]?.[k]));
   if(changes(a,b,['readBy'])&&readOk)return allow();
   if(a.sender!==uid&&changes(a,b,['readBy','readAt'])&&readOk&&b.readBy.includes(uid)&&stamp('readAt'))return allow();
   if(a.sender===uid&&changes(a,b,['text','editedAt'])&&str(b.text,1,800000)&&at(b.editedAt,now))return allow();
   if(changes(a,b,['reactions'])&&map(b.reactions)&&changes(a.reactions??{},b.reactions,[uid])&&str(b.reactions[uid]??'',0,64))return allow();
  }
  return deny();
 }
 if(p[0]==='voiceCalls'){
  const denyCall=()=>{throw new ApiError(403,'permission-denied','Sunucu/sinyalleşme izni reddedildi (oturum veya kural yetkisi eksik).');};
  if(p.length===4&&p[2]==='candidates'){
   const call=await read('voiceCalls/'+p[1]);
   if(!await voice(call))return denyCall();
   if(remove)return allow();
   if(create&&['ringing','accepted'].includes(call.state)
      &&(call.state==='accepted'||!expired(call,now,90000))
      &&only(b,['owner','candidate','sdpMid','sdpMLineIndex'])&&b.owner===uid&&str(b.candidate,0,2500)
      &&(b.sdpMid===null||typeof b.sdpMid==='string')
      &&(b.sdpMLineIndex===null||Number.isSafeInteger(b.sdpMLineIndex)))return allow();
   return denyCall();
  }
  if(p.length!==2)return denyCall();
  if(create&&await voice(b)&&only(b,['sourceKey','sourceType','sourceId','caller','callee','state','offer','createdAt','video'])
     &&b.caller===uid&&typeof(b.video??false)==='boolean'&&b.state==='ringing'&&at(b.createdAt,now)&&description(b.offer,'offer')
     &&!await blocked(uid,b.callee))return allow();
  if(!await voice(a))return denyCall();
  if(remove&&a.caller===uid&&(a.state==='ended'||a.state==='ringing'&&expired(a,now,90000)))return allow();
  if(update){
   if(a.state==='ringing'&&a.callee===uid&&!expired(a,now,90000)&&changes(a,b,['state','answer','startedAt'])
      &&b.state==='accepted'&&at(b.startedAt,now)&&description(b.answer,'answer'))return allow();
   if(changes(a,b,['state','endedAt','endReason'])&&b.state==='ended'&&at(b.endedAt,now)
      &&(!Object.hasOwn(b,'endReason')||[
       'unanswered','rejected','caller_cancelled','call_ended','connection_timeout',
       'connection_failed','connection_lost','setup_failed','account_changed',
      ].includes(b.endReason)))return allow();
  }
  return denyCall();
 }
 if(p[0]==='chatMedia'){
  if(p.length===4&&['chunks','preview'].includes(p[2])){
   const media=await read('chatMedia/'+p[1]);
   if(!await mediaMember(media))return deny();
   if(remove&&mediaRemoval(media,uid,now))return allow();
   // Bir kez acilan fotograf: butun alicilar actiktan sonra parcalari alici da silebilir.
   if(remove&&p[2]==='chunks'&&media.viewOnce===true){
    const chat=await read('chats/'+media.chatId);
    if(chat?.members?.every(u=>u===media.owner||media.opened?.[u] instanceof Instant))return allow();
   }
   if(p[2]==='preview'&&media.viewOnce===true)return deny();
   if(!create||media.owner!==uid||media.ready!==false||mediaExpired(media,now)||!only(b,['bytes','iv'])
      ||!Buffer.isBuffer(b.bytes)||b.bytes.length<1)return deny();
   if(media.coupleId===null?Object.hasOwn(b,'iv'):!Buffer.isBuffer(b.iv)||b.iv.length!==16)return deny();
   if(p[2]==='preview')return p[3]==='image'&&media.kind==='photo'&&b.bytes.length<=24592?allow():deny();
   return /^(0|[1-9][0-9]{0,2})$/.test(p[3])&&Number(p[3])<media.chunks&&b.bytes.length<=460816?allow():deny();
  }
  if(p.length!==2)return deny();
  if(create&&only(b,['owner','chatId','coupleId','name','kind','size','chunks','createdAt','ready','instantCapture','senderDownloadOk','recipientDownloadOk','downloadUsed','downloadable','viewOnce'])&&b.owner===uid
     &&(!Object.hasOwn(b,'viewOnce')||b.viewOnce===true&&b.kind==='photo'&&typeof b.chatId==='string'&&b.downloadable===false&&!b.instantCapture)
     &&(!Object.hasOwn(b,'instantCapture')||b.instantCapture===true&&b.kind==='photo')
     // Yalnizca foto/video "indirilemez" isaretlenebilir; sonradan yalnizca gonderen degistirir.
     &&(!Object.hasOwn(b,'downloadable')||b.downloadable===false&&['photo','video'].includes(b.kind))
     &&(!Object.hasOwn(b,'senderDownloadOk')||typeof b.senderDownloadOk==='boolean')
     &&(!Object.hasOwn(b,'recipientDownloadOk')||typeof b.recipientDownloadOk==='boolean')
     &&(!Object.hasOwn(b,'downloadUsed')||typeof b.downloadUsed==='boolean')
     &&(typeof b.chatId==='string'&&b.coupleId===null||typeof b.coupleId==='string'&&b.chatId===null)
     &&await mediaMember(b)&&!(typeof b.chatId==='string'&&await blockedChat(b.chatId))&&str(b.name,1,800)&&['file','photo','video','audio'].includes(b.kind)
     &&integer(b.size,1,104857600)
     &&integer(b.chunks,1,228)&&b.chunks===Math.ceil(b.size/460800)&&at(b.createdAt,now)&&b.ready===false)return allow();
  if(!await mediaMember(a))return deny();
  if(remove&&mediaRemoval(a,uid,now)&&!await readAfter(path+'/preview/image'))return allow();
  // Bir kez acilan: alici yalnizca kendi acilis damgasini bir kere yazar; sure ve indirme degismez.
  if(update&&a.viewOnce===true){
   if(a.owner!==uid&&a.ready===true&&!mediaExpired(a,now)&&changes(a,b,['opened'])&&map(b.opened)
      &&a.opened?.[uid]==null&&at(b.opened[uid],now)
      &&Object.keys(a.opened??{}).every(k=>Object.hasOwn(b.opened,k))
      &&Object.keys(b.opened).every(k=>k===uid||equal(b.opened[k],a.opened?.[k])))return allow();
   if(a.owner===uid&&(changes(a,b,['ready'])&&a.ready===false&&b.ready===true&&!mediaExpired(a,now)
      ||changes(a,b,['deleteRequestedAt'])&&at(b.deleteRequestedAt,now)))return allow();
   return deny();
  }
  // Sahibi olmayan uye yalnizca su anki bitis tarihi icin uzatma isteyebilir.
  if(update&&a.owner!==uid&&a.ready===true&&!mediaExpired(a,now)&&changes(a,b,['extendRequestedFor'])
     &&at(b.extendRequestedFor,mediaExpiry(a))&&!(typeof a.chatId==='string'&&await blockedChat(a.chatId)))return allow();
  if(update&&a.owner===uid
     &&(changes(a,b,['ready'])&&a.ready===false&&b.ready===true&&!mediaExpired(a,now)
       ||changes(a,b,['deleteRequestedAt'])&&at(b.deleteRequestedAt,now)
       ||a.ready===true&&!mediaExpired(a,now)&&changes(a,b,['expiresAt'])
         &&b.expiresAt instanceof Instant&&before(now,b.expiresAt)&&before(mediaExpiry(a),b.expiresAt)
       ||a.ready===true&&!mediaExpired(a,now)&&['photo','video'].includes(a.kind)&&changes(a,b,['downloadable'])
         &&typeof b.downloadable==='boolean'))return allow();
  if(update&&a.instantCapture===true&&a.ready===true&&!mediaExpired(a,now)&&a.downloadable!==false){
   if(uid===a.owner&&a.senderDownloadOk!==true&&changes(a,b,['senderDownloadOk'])&&b.senderDownloadOk===true)return allow();
   if(uid!==a.owner&&a.recipientDownloadOk!==true&&changes(a,b,['recipientDownloadOk'])&&b.recipientDownloadOk===true)return allow();
   if(a.senderDownloadOk===true&&a.recipientDownloadOk===true&&a.downloadUsed!==true&&changes(a,b,['downloadUsed'])&&b.downloadUsed===true)return allow();
  }
  return deny();
 }
 if(p[0]==='mediaDownloadRequests'&&p.length===2){
  if(remove&&a&&[a.ownerUid,a.requesterUid].includes(uid))return allow();
  if(!b||typeof b.mediaId!=='string')return deny();
  const media=await readAfter('chatMedia/'+b.mediaId);
  if(!media||media.ready!==true||mediaExpired(media,now)||!await mediaMember(media))return deny();
  const freshRequest=only(b,['mediaId','ownerUid','requesterUid','sourceKey','status','requestedAt','expiresAt'])
     &&p[1]===b.mediaId+'_'+uid&&b.requesterUid===uid&&b.ownerUid===media.owner&&media.owner!==uid
     &&['photo','video'].includes(media.kind)&&media.downloadable!==false
     &&b.sourceKey===(typeof media.chatId==='string'?'chat/'+media.chatId:'couple/'+media.coupleId)
     &&at(b.expiresAt,mediaExpiry(media))&&b.status==='pending'&&at(b.requestedAt,now);
  if(freshRequest&&typeof media.chatId==='string'&&await blockedChat(media.chatId))return deny();
  if(create&&freshRequest)return allow();
  // Her indirme ayri izin ister: kullanilan veya reddedilen istek yeniden
  // "bekliyor" olarak acilabilir; onceki izin yeni indirmeye gecmez.
  if(update&&a.requesterUid===uid&&['used','declined'].includes(a.status)&&b.mediaId===a.mediaId&&freshRequest)return allow();
  if(update&&a.ownerUid===uid&&media.owner===uid&&changes(a,b,['expiresAt'])
     &&at(b.expiresAt,mediaExpiry(media)))return allow();
  if(update&&a.ownerUid===uid&&media.owner===uid&&a.status==='pending'&&changes(a,b,['status','decidedAt'])
     &&['approved','declined'].includes(b.status)&&at(b.decidedAt,now))return allow();
  if(update&&a.requesterUid===uid&&a.status==='approved'&&media.downloadable!==false&&changes(a,b,['status','usedAt'])&&b.status==='used'&&at(b.usedAt,now))return allow();
  return deny();
 }
 if(p[0]==='sharedLocations'&&p.length===2){
  const latitudeOk=v=>typeof v==='number'&&v>=-90&&v<=90,longitudeOk=v=>typeof v==='number'&&v>=-180&&v<=180;
  const liveMs=a&&[15,60,480].includes(a.liveMinutes)?a.liveMinutes*60000:0;
  // Canli konum: yalnizca paylasan, yalnizca sure dolmadan ve yalnizca konumu gunceller.
  if(update&&liveMs&&a.owner===uid&&await mediaMember(a)&&!(typeof a.chatId==='string'&&await blockedChat(a.chatId))
     &&!expired(a,now,liveMs)&&changes(a,b,['latitude','longitude','updatedAt'])
     &&latitudeOk(b.latitude)&&longitudeOk(b.longitude)&&at(b.updatedAt,now))return allow();
  if(create&&only(b,['owner','chatId','coupleId','latitude','longitude','createdAt','liveMinutes'])&&b.owner===uid
     &&(!Object.hasOwn(b,'liveMinutes')||[15,60,480].includes(b.liveMinutes))
     &&(typeof b.chatId==='string'&&b.coupleId===null||typeof b.coupleId==='string'&&b.chatId===null)
     &&await mediaMember(b)&&!(typeof b.chatId==='string'&&await blockedChat(b.chatId))&&typeof b.latitude==='number'&&b.latitude>=-90&&b.latitude<=90
     &&typeof b.longitude==='number'&&b.longitude>=-180&&b.longitude<=180&&at(b.createdAt,now))return allow();
  if(remove&&await mediaMember(a)&&(a.owner===uid||expired(a,now,liveMs||3600000)))return allow();
  return deny();
 }
 if(p[0]==='accountCodeAliases'&&p.length===2&&create&&/^[0-9]{12}$/.test(p[1])
    &&only(b,['owner','email'])&&b.owner===uid&&b.email===email&&/^[a-f0-9]{32}@accounts[.]neural[.]invalid$/.test(b.email??'')
    &&!await read('accountLoginCodes/'+uid)&&(await readAfter('accountLoginCodes/'+uid))?.code===p[1])return allow();
 if(p[0]==='accountLoginCodes'&&p.length===2&&create&&p[1]===uid&&only(b,['code'])&&/^[0-9]{12}$/.test(b.code??'')
    &&(await readAfter('accountCodeAliases/'+b.code))?.owner===uid)return allow();
 if(p[0]==='accountUsernames'&&p.length===2&&create&&/^[a-z0-9_]{3,24}$/.test(p[1])
    &&only(b,['owner','email'])&&b.owner===uid&&b.email===email&&/^[a-f0-9]{32}@accounts[.]neural[.]invalid$/.test(b.email??'')
    &&(await readAfter('accountLoginNames/'+uid))?.name===p[1]){
  // Değiştirmede eski ad aynı işlemde silinmeli; yoksa onunla giriş açık kalır.
  const old=(await read('accountLoginNames/'+uid))?.name;
  if(!old||!await readAfter('accountUsernames/'+old))return allow();
 }
 if(p[0]==='accountUsernames'&&p.length===2&&remove&&a?.owner===uid){
  const next=(await readAfter('accountLoginNames/'+uid))?.name;
  if(next&&next!==p[1])return allow();
 }
 if(p[0]==='accountLoginNames'&&p.length===2&&b&&p[1]===uid&&only(b,['name'])&&/^[a-z0-9_]{3,24}$/.test(b.name??'')
    &&(await readAfter('accountUsernames/'+b.name))?.owner===uid
    &&(!a?.name||a.name!==b.name&&!await readAfter('accountUsernames/'+a.name)))return allow();
 if(p[0]==='accountEmailAliases'&&p.length===2&&create&&/^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(p[1])
    &&!p[1].endsWith('@accounts.neural.invalid')
    &&only(b,['owner','email'])&&b.owner===uid&&b.email===email&&/^[a-f0-9]{32}@accounts[.]neural[.]invalid$/.test(b.email??'')
    &&(await readAfter('accountLoginEmails/'+uid))?.email===p[1]){
  // Değiştirmede eski e-posta aynı işlemde silinmeli; yoksa onunla giriş açık kalır.
  const old=(await read('accountLoginEmails/'+uid))?.email;
  if(!old||!await readAfter('accountEmailAliases/'+old))return allow();
 }
 if(p[0]==='accountEmailAliases'&&p.length===2&&remove&&a?.owner===uid){
  const next=(await readAfter('accountLoginEmails/'+uid))?.email;
  if(next&&next!==p[1])return allow();
 }
 if(p[0]==='accountLoginEmails'&&p.length===2&&b&&p[1]===uid&&only(b,['email'])
    &&/^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(b.email??'')&&!String(b.email).endsWith('@accounts.neural.invalid')
    &&(await readAfter('accountEmailAliases/'+b.email))?.owner===uid
    &&(!a?.email||a.email!==b.email&&!await readAfter('accountEmailAliases/'+a.email)))return allow();
 return deny();
}
