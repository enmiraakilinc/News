// Hesap, arama ve bildirim gibi sunucu işlerini toplar.
import {randomUUID} from 'node:crypto';
import {ApiError} from './access.mjs';
import {ServiceStore,str,bool,members,requirePair} from './service_store.mjs';
import {deliverPush} from './push_transport.mjs';

function wakeNote(body){
 const raw=typeof body?.note==='string'?body.note:'';
 return raw.replace(/[\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim().slice(0,60);
}

export function loginNameKey(value){
 let text=String(value??'').trim().toLocaleLowerCase('tr-TR').replace(/\u0307/g,'');
 const folded={ç:'c',ğ:'g',ı:'i',ö:'o',ş:'s',ü:'u',â:'a',î:'i',û:'u'};
 text=[...text].map(ch=>folded[ch]??ch).join('').replace(/[^a-z0-9_]/g,'');
 return /^[a-z0-9_]{3,24}$/.test(text)?text:null;
}
export function loginEmailKey(value){
 const text=String(value??'').trim().toLowerCase();
 if(!/^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(text)||text.endsWith('@accounts.neural.invalid'))return null;
 return text;
}
const HEARTS={red:'❤️',orange:'🧡',yellow:'💛',green:'💚',blue:'💙',purple:'💜',black:'🖤',white:'🤍',brown:'🤎'};

export class Services {
 constructor(pool,{push=deliverPush,isBanned=async()=>false}={}){this.store=new ServiceStore(pool);this.push=push;this.isBanned=isBanned;this.deadTokens=new Set();}
 async account(body,auth,ip){
  if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
  const login=typeof body.login==='string'?body.login.trim():'';
  const compact=String(body.code??login).replace(/[\s-]/g,'').toLowerCase();
  const bucket=(/^\d{12}$/.test(compact)?compact:login.toLowerCase()).slice(0,80);
  if(!bucket)throw new ApiError(400,'invalid-argument','Kullanıcı adını, e-postanı veya hesap kodunu yaz.');
  for(const [key,limit] of [['ip:'+ip,20],['uid:'+auth.uid,10],['login:'+bucket,6]]){
   if(!await this.store.reserve(key,limit))throw new ApiError(429,'resource-exhausted','Çok fazla deneme yapıldı. 10 dakika sonra yeniden dene.');
  }
  let path=null;
  if(/^\d{12}$/.test(compact))path='accountCodeAliases/'+compact;
  else if(login.includes('@')){
   const emailKey=loginEmailKey(login);
   if(emailKey)path='accountEmailAliases/'+emailKey;
  }else{
   const nameKey=loginNameKey(login);
   if(nameKey)path='accountUsernames/'+nameKey;
  }
  if(!path)throw new ApiError(404,'not-found','Hesap kodu veya şifre yanlış.');
  const alias=await this.store.get(path),email=str(alias,'email');
  if(!/^[a-f0-9]{32}@accounts\.neural\.invalid$/.test(email??''))throw new ApiError(404,'not-found','Hesap kodu veya şifre yanlış.');
  return {email};
 }
 // İki taraftan biri diğerini engellediyse arama ve uyandırma iletilmez (sql/022).
 async blocked(a,b){
  const blocks=async(owner,other)=>(await this.store.get('chatAccounts/'+owner+'/personalConfig/blocked'))
   ?.peers?.arrayValue?.values?.some(v=>v.stringValue===other)===true;
  return await blocks(a,b)||await blocks(b,a);
 }
 async call(body,auth){
  if(!/^[A-Za-z0-9]{20}$/.test(body.id??'')||!['ring','end'].includes(body.action))throw new ApiError(400,'invalid-argument','Geçersiz arama.');
  const call=await this.store.get('voiceCalls/'+body.id),caller=str(call,'caller'),callee=str(call,'callee');
  if(!auth.uid||![caller,callee].includes(auth.uid))throw new ApiError(403,'permission-denied','Bu aramaya erişemezsin.');
  await requirePair(this.store,str(call,'sourceType')+'/'+str(call,'sourceId'),caller,callee);
  const ringing=body.action==='ring',age=Date.now()-Date.parse(call?.createdAt?.timestampValue);
  if(ringing&&(auth.uid!==caller||str(call,'state')!=='ringing'||!Number.isFinite(age)||age < -5000||age>60000)||!ringing&&str(call,'state')!=='ended')throw new ApiError(409,'failed-precondition','Arama sona ermiş.');
  if(!await this.store.reserve('call:'+body.id+':'+body.action+':'+auth.uid,3,60000))throw new ApiError(429,'resource-exhausted','Arama isteği zaten iletildi.');
  const recipient=ringing?callee:(auth.uid===caller?callee:caller);
  if(await this.isBanned(auth.uid)||await this.isBanned(recipient))throw new ApiError(403,'permission-denied','Bu kişiyle işlem yapılamaz.');
  if(ringing&&await this.blocked(caller,callee))throw new ApiError(403,'permission-denied','Bu kişiyle işlem yapılamaz.');
  const devices=await this.store.list('chatAccounts/'+recipient+'/callDevices');
  const sourceKey=str(call,'sourceType')+'/'+str(call,'sourceId');
  const createdAt=Date.parse(call?.createdAt?.timestampValue);
  let count=0,failed=false;
  // En yeni kayit once: eski kurulumlarin token'lari guncel telefonu ilk 5 disina itmesin.
  const sends=devices.filter(d=>bool(d,'enabled')&&str(d,'token'))
   .sort((a,b)=>String(b.updatedAt?.timestampValue??'').localeCompare(String(a.updatedAt?.timestampValue??'')))
   .slice(0,5)
   .map(device=>this.push({token:str(device,'token'),data:{
    type:ringing?'voice_call':'voice_call_end',callId:body.id,recipientUid:recipient,
    ...(ringing?{callerUid:caller,sourceKey,createdAt:String(createdAt),video:String(bool(call,'video'))}:{}),
   },android:{priority:'HIGH',ttl:'60s',collapse_key:'call_'+body.id}}));
  for(const result of await Promise.allSettled(sends)){
   if(result.status==='fulfilled'&&result.value)count++;
   else failed=true;
  }
  if(ringing&&!count){
   console.warn(JSON.stringify({event:'call_notification_unavailable',reason:failed?'push_failed':'no_enabled_device'}));
   return {message:'Arama bildirimi kullanılamıyor; araman uygulama içinden sürdürülebilir.'};
  }
  return {message:count?'Arama bildirimi iletildi.':'Arama bildirimi gönderimi tamamlandı.'};
 }
 async notifyChatMessages(paths,auth,requestId){
  if(!auth.uid||!Array.isArray(paths))return;
  const targets=[];
  const seenPaths=new Set();
  for(const path of paths.slice(0,50)){
   if(seenPaths.has(path))continue;
   seenPaths.add(path);
   const match=/^chats\/([A-Za-z0-9_-]{1,200})\/messages\/([A-Za-z0-9_-]{1,200})$/.exec(path);
   if(!match)continue;
   try{
    const [,chatId,messageId]=match;
    const [chat,message]=await Promise.all([this.store.get('chats/'+chatId),this.store.get(path)]);
    if(!message){console.warn(JSON.stringify({event:'chat_notification_message_unreadable',chatId}));continue;}
    if(message.scheduled?.booleanValue!==false)continue;
    const recipients=members(chat).filter(uid=>uid!==auth.uid);
    const recipientDevices=await Promise.all(recipients.map(async recipientUid=>{
     const chats=await this.store.list('chatAccounts/'+recipientUid+'/chatDevices');
     // Call opt-in is separate from message notifications. Do not use call
     // tokens as a fallback when the recipient disabled chat notifications.
     return {recipientUid,devices:chats};
    }));
    let registered=0;
    for(const {recipientUid,devices} of recipientDevices){
     if(await this.isBanned(recipientUid))continue;
     // En yeni kayitlar once denenir; FCM'in "kayitli degil" dedigi eski
     // token'lar bu surec boyunca bir daha denenmez.
     const fresh=devices.filter(d=>str(d,'token')&&!this.deadTokens.has(str(d,'token')))
      .sort((a,b)=>String(b.updatedAt?.timestampValue??'').localeCompare(String(a.updatedAt?.timestampValue??'')));
     for(const device of fresh.slice(0,5)){
      targets.push({token:str(device,'token'),recipientUid,chatId,messageId});
      registered++;
     }
    }
    if(!registered)console.warn(JSON.stringify({event:'chat_notification_no_targets',chatId,recipients:recipients.length}));
   }catch(error){
    console.error(JSON.stringify({event:'chat_notification_failed',code:String(error.code??'unknown').slice(0,50)}));
   }
  }
  for(let index=0;index<targets.length;index+=10){
   const batch=targets.slice(index,index+10);
   const results=await Promise.allSettled(batch.map(target=>this.push({
    token:target.token,
    data:{type:'chat',recipientUid:target.recipientUid,chatId:target.chatId,messageId:target.messageId,eventId:requestId+'_'+target.messageId},
    android:{priority:'HIGH',ttl:'3600s'},
   })));
   results.forEach((result,i)=>{
    if(result.status!=='rejected'&&result.value)return;
    const code=String(result.reason?.code??result.reason?.message??'unavailable').slice(0,60);
    if(code==='http_404'||code==='http_410'){
     if(this.deadTokens.size>5000)this.deadTokens.clear();
     this.deadTokens.add(batch[i].token);
    }
    console.error(JSON.stringify({event:'chat_notification_push_failed',code}));
   });
  }
 }
 // Nazik bildirimler (aklımdasın, sıra sende): mesaj bildirimi cihazlarına gider.
 async pushQuiet(recipientUid,data){
  const devices=(await this.store.list('chatAccounts/'+recipientUid+'/chatDevices'))
   .filter(d=>str(d,'token')&&!this.deadTokens.has(str(d,'token')))
   .sort((a,b)=>String(b.updatedAt?.timestampValue??'').localeCompare(String(a.updatedAt?.timestampValue??'')))
   .slice(0,5);
  let count=0;
  const results=await Promise.allSettled(devices.map(d=>this.push({token:str(d,'token'),data,android:{priority:'HIGH',ttl:'3600s'}})));
  results.forEach((result,i)=>{
   if(result.status==='fulfilled'){if(result.value)count++;return;}
   const code=String(result.reason?.code??result.reason?.message??'unavailable').slice(0,60);
   if(code==='http_404'||code==='http_410')this.deadTokens.add(str(devices[i],'token'));
   console.error(JSON.stringify({event:'quiet_push_failed',type:data.type,code}));
  });
  return count;
 }
 async heart(body,auth){
  const {sourceKey,recipientUid}=body,uid=auth.uid;
  await requirePair(this.store,sourceKey,uid,recipientUid);
  if(await this.isBanned(uid)||await this.isBanned(recipientUid)||await this.blocked(uid,recipientUid))throw new ApiError(403,'permission-denied','Bu kişiyle işlem yapılamaz.');
  if(!await this.store.reserve('heart:'+uid+':'+recipientUid,1,60000))throw new ApiError(429,'resource-exhausted','Dakikada bir kalp gönderebilirsin.');
  // Eski istemci renk yollamaz; bilinmeyen deger de kirmizi sayilir.
  const color=Object.hasOwn(HEARTS,body.color)?body.color:'red';
  const count=await this.pushQuiet(recipientUid,{type:'heart',recipientUid,color,eventId:randomUUID()});
  return {message:count?'Kalp gönderildi '+HEARTS[color]:'Kalp iletilemedi. Karşı tarafta bu bildirim kapalı olabilir.'};
 }
 // commit'in bildirdiği yeni cevaplar. Cevabın kendisi buraya hiç gelmez.
 async notifyAnswers(answered,auth,now=Date.now()){
  for(const {coupleId,date,uids} of answered??[]){
   // Eski bir günün kuyruktan geç gelen cevabı "sıra sende" demesin.
   if(!(Math.abs(Date.parse(date+'T12:00:00Z')-now)<=36*3600000))continue;
   for(const recipientUid of members(await this.store.get('couples/'+coupleId))){
    if(recipientUid===auth.uid||uids.includes(recipientUid))continue;
    if(await this.isBanned(recipientUid)||await this.blocked(auth.uid,recipientUid))continue;
    if(!await this.store.reserve('turn:'+coupleId+':'+recipientUid+':'+date,1,86400000))continue;
    await this.pushQuiet(recipientUid,{type:'turn',recipientUid,eventId:randomUUID()});
   }
  }
 }
 async nudge(path,body,auth,{scheduled=false}={}){
  const note=wakeNote(body);
  const {sourceKey,recipientUid}=body,uid=auth.uid;
  await requirePair(this.store,sourceKey,uid,recipientUid);
  const key=uid+':'+recipientUid;
  if(path==='/nudge/cancel'){await this.store.cancel(key);return {message:'Zamanlanmış uyandırma iptal edildi.'};}
  // Zamanlanmis ve eski istemci uyandirmalari da buradan gecer.
  if(await this.isBanned(uid)||await this.isBanned(recipientUid)||await this.blocked(uid,recipientUid))throw new ApiError(403,'permission-denied','Bu kişiyle işlem yapılamaz.');
  const permissions=(await this.store.list('chatAccounts/'+recipientUid+'/wakePermissions')).filter(p=>bool(p,'enabled')&&str(p,'sourceKey')===sourceKey&&/^[a-f0-9]{32}$/.test(str(p,'deviceId')??''));
  if(!permissions.length)throw new ApiError(403,'permission-denied','Bu kişi bu sohbetten uyandırılmayı açmamış.');
  if(path==='/nudge/schedule'){
   if(!Number.isSafeInteger(body.fireAt)||body.fireAt<Date.now()+30000||body.fireAt>Date.now()+86400000)throw new ApiError(400,'invalid-argument','30 saniye ile 24 saat arasında bir zaman seç.');
   await this.store.schedule(key,{uid,sourceKey,recipientUid,fireAt:body.fireAt,eventId:randomUUID(),note});
   return {message:'Uyandırma zamanlandı. Telefonun interneti ve gerekli izinleri açık olmalı.'};
  }
  const eventId=scheduled?body.eventId:randomUUID();let count=0;
  let failed=false;
  for(const permission of permissions.slice(0,5)){
   const deviceId=str(permission,'deviceId');
   let device=await this.store.get('chatAccounts/'+recipientUid+'/wakeDevices/'+deviceId);
   // A permission can outlive its wake-specific token row (for example after
   // reinstall). Reuse the same device's chat token only; never another device.
   if(!str(device,'token'))device=await this.store.get('chatAccounts/'+recipientUid+'/chatDevices/'+deviceId);
   if(!str(device,'token'))continue;
   try{
    if(await this.push({token:str(device,'token'),data:{
     type:'wake',sourceKey,senderUid:uid,recipientUid,eventId,sentAt:String(Date.now()),note,
     deviceId:str(permission,'deviceId'),volume:String(Math.max(0,Math.min(1,Number(permission.volume?.doubleValue??permission.volume?.integerValue??0.3)))),
    },android:{priority:'HIGH',ttl:'60s',collapse_key:'wake'}}))count++;
    else failed=true;
   }catch(error){failed=true;console.error(JSON.stringify({event:'wakeup_push_failed',code:String(error.code??error.cause?.code??error.name??'unknown').slice(0,50),msg:String(error.message??error).slice(0,120)}));}
  }
  if(!count)throw new ApiError(503,'unavailable',failed
   ?'Bildirim sunucusuna ulaşılamadı. Biraz sonra yeniden dene.'
   :'İstek iletilemedi. Karşı telefonun uyandırma iznini ve bildirim bağlantısını kontrol edin.');
  return {message:'Uyandırma isteği iletildi.'};
 }
 async scheduled(){
  for(const job of await this.store.claim()){
   let retry=false;
   try{if(Date.now()-job.payload.fireAt<=90000)await this.nudge('/nudge',job.payload,{uid:job.payload.uid},{scheduled:true});}
   catch(e){retry=!(e instanceof ApiError)||e.status>=500||e.status===429;}
   await this.store.complete(job.key,job.payload.eventId,retry);
  }
 }
}
