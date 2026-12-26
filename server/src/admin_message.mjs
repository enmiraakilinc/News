// Panelden güncelleme mesajı: yöneticinin birebir sohbetlerine, uygulamanın normal
// mesajıyla aynı yoldan (commit + yazma kuralları + sohbet bildirimi) yazar.
// Parola, metin ve alıcılar loglanmaz.
import {createHash} from 'node:crypto';
import {ApiError} from './access.mjs';
import {commit} from './commit.mjs';
import {accountAccess} from './admin_accounts.mjs';

export const MAX_MESSAGE=4000;
export const MAX_RECIPIENTS=50;
const invalid=message=>new ApiError(400,'invalid-argument',message);

// Satır güvenliği yöneticinin kendi gözüyle uygulanır. Listeden kaldırdığı (hidden) sohbetler çıkmaz.
export async function listRecipients(pool,adminUid){
 if(!adminUid)throw new ApiError(503,'unavailable','Sunucuda NEURAL_ADMIN_UID ayarlanmamış.');
 const db=await pool.connect();
 let rows;
 try{
  await db.query('BEGIN READ ONLY');
  await db.query("SELECT set_config('neural.uid',$1,true)",[adminUid]);
  rows=(await db.query(`SELECT c.document_id AS id,c.document->'fields' AS chat,k.document->'fields' AS contact
    FROM neural.documents c
    LEFT JOIN neural.documents k ON k.path='chatAccounts/'||$1::text||'/contacts/'||c.document_id
    WHERE c.parent_path='chats' AND c.document #> '{fields,members,arrayValue,values}' @> $2::jsonb
    ORDER BY c.document #>> '{fields,updatedAt,timestampValue}' DESC NULLS LAST LIMIT 500`,
   [adminUid,JSON.stringify([{stringValue:adminUid}])])).rows;
  await db.query('COMMIT');
 }catch(error){await db.query('ROLLBACK');throw error;}finally{db.release();}
 return rows.flatMap(({id,chat,contact})=>{
  const members=chat?.members?.arrayValue?.values?.map(v=>v.stringValue)??[];
  const uid=members.find(member=>member!==adminUid);
  if(chat?.group?.booleanValue===true||members.length!==2||!uid||contact?.hidden?.booleanValue===true)return [];
  const name=contact?.alias?.stringValue||chat.names?.mapValue?.fields?.[uid]?.stringValue||uid;
  return [{chatId:id,uid,name}];
 });
}

/** Uygulama hesabı parolasını Firebase'de doğrular; parola hiçbir yerde tutulmaz. */
export async function verifyAppPassword({authAdmin,adminUid,password,apiKey,fetcher=fetch}){
 if(!apiKey)throw new ApiError(503,'unavailable','Sunucuda FIREBASE_API_KEY ayarlanmamış.');
 const unavailable=()=>new ApiError(503,'unavailable','Parola şu an doğrulanamıyor. Sunucudaki FIREBASE_API_KEY ayarını ve bağlantıyı kontrol et.');
 const {email}=await authAdmin.getUser(adminUid);
 let response,data;
 try{
  response=await fetcher('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key='+encodeURIComponent(apiKey),
   {method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true}),signal:AbortSignal.timeout(10000)});
  data=await response.json();
 }catch{throw unavailable();}
 if(!response.ok&&!/INVALID_PASSWORD|INVALID_LOGIN_CREDENTIALS|USER_DISABLED|TOO_MANY_ATTEMPTS/.test(data?.error?.message??''))throw unavailable();
 // 401 paneli oturumdan atardı; yanlış parola 403 döner.
 if(!response.ok||data.localId!==adminUid)throw new ApiError(403,'permission-denied','Uygulama hesabı parolası doğrulanamadı.');
}

// Aynı gönderim + aynı sohbet hep aynı kimlikleri üretir; commit_receipts ikinci yazmayı engeller.
export function messageCommit(batchId,chatId,text,adminUid){
 const h=createHash('sha256').update(batchId+'\n'+chatId).digest('hex');
 const requestId=`${h.slice(0,8)}-${h.slice(8,12)}-4${h.slice(13,16)}-8${h.slice(17,20)}-${h.slice(20,32)}`;
 const now={transformValue:{operation:'serverTimestamp'}};
 const value=stringValue=>({stringValue});
 // Alanlar ChatService.send ile birebir aynıdır.
 return {requestId,operations:[
  {type:'set',path:`chats/${chatId}/messages/${h.slice(32)}`,fields:{
   sender:value(adminUid),text:value(text),sentAt:now,openAt:now,scheduled:{booleanValue:false},
   readBy:{arrayValue:{values:[value(adminUid)]}},replyTo:{nullValue:null}}},
  {type:'update',path:'chats/'+chatId,fields:[{field:['updatedAt'],value:now}]},
 ]};
}

export async function sendAdminMessage(body,{pool,services,authAdmin,adminUid,apiKey,fetcher,write=commit}){
 const {batchId,password,chatIds}=body??{};
 const text=typeof body?.text==='string'?body.text.trim():'';
 if(!/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(batchId??''))throw invalid('Gönderim kimliği geçersiz.');
 if(!text||text.length>MAX_MESSAGE)throw invalid(`Mesaj 1–${MAX_MESSAGE} karakter olmalı.`);
 if(!Array.isArray(chatIds)||!chatIds.length||chatIds.length>MAX_RECIPIENTS||new Set(chatIds).size!==chatIds.length
   ||!chatIds.every(id=>typeof id==='string'&&/^[A-Za-z0-9_-]{1,200}$/.test(id)))throw invalid(`1–${MAX_RECIPIENTS} alıcı seç.`);
 if(typeof password!=='string'||!password||password.length>200)throw invalid('Uygulama hesabı parolanı yaz.');
 const known=new Map((await listRecipients(pool,adminUid)).map(r=>[r.chatId,r]));
 if(!chatIds.every(id=>known.has(id)))throw invalid('Alıcı listesi değişmiş. Paneli yenile.');
 // Parola denemeleri de bu sınıra girer.
 if(!await services.store.reserve('panel-message',10))throw new ApiError(429,'resource-exhausted','Çok fazla gönderim denemesi. 10 dakika sonra yeniden dene.');
 await verifyAppPassword({authAdmin,adminUid,password,apiKey,fetcher});
 const auth={uid:adminUid},results=[];
 for(const chatId of chatIds){
  const {uid,name}=known.get(chatId);
  try{
   const access=await accountAccess(pool,uid);
   if(access.banned||access.deleted)throw new ApiError(403,'permission-denied','Hesap engelli veya kapatılmış.');
   const result=await write(pool,messageCommit(batchId,chatId,text,adminUid),auth);
   results.push({chatId,name,status:result.createdMessages.length?'sent':'duplicate'});
   void services.notifyChatMessages(result.createdMessages,auth,result.requestId).catch(error=>{
    console.error(JSON.stringify({event:'chat_notification_failed',code:String(error.code??'unknown').slice(0,50)}));
   });
  }catch(error){
   if(!(error instanceof ApiError))console.error(JSON.stringify({event:'panel_message_failed',code:String(error.code??'unknown').slice(0,50)}));
   results.push({chatId,name,status:'failed',message:error instanceof ApiError?error.message:'Gönderilemedi.'});
  }
 }
 return {results};
}
