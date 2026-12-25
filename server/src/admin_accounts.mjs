import {createHash,randomBytes} from 'node:crypto';
import {ApiError} from './access.mjs';
import {loginNameKey,loginEmailKey} from './services.mjs';
import {str,members as memberList} from './service_store.mjs';


export async function listAccounts(pool) {
 // Satir guvenligi API rolune hesap belgelerini gostermez; liste ayricalikli ve
 // yalnizca bu alanlari donduren fonksiyondan okunur (sql/015_admin_account_list.sql).
 const result = await pool.query('SELECT * FROM neural.admin_list_accounts()');
 return {rows:result.rows.map(row=>({
  uid:row.uid,username:row.username,displayName:row.display_name,email:row.email,
  status:row.online?'Çevrimiçi':'Çevrimdışı',lastSeenAt:row.last_seen_at,activity:row.activity
 }))};
}

/// Tamamlanmamis her talep onaylanabilir: yeni talepler 'pending', eski
/// surumlerin e-posta yolundan gelenler 'sent' veya 'error' olarak kaydedilir.
export const OPEN_RESET_STATUSES=['pending','sent','error'];

export async function listPasswordResetLogs(pool) {
 await ensurePasswordResetSchema(pool);
 // Kullanici adlari satir guvenligi nedeniyle dogrudan okunamaz; hesap listesi
 // fonksiyonundan eslenir (uid yoksa e-postadan).
 const logs=await pool.query(`SELECT l.id,COALESCE(l.uid,a.uid) AS uid,l.email,l.requested_at,l.status,l.detail,
   a.username,a.display_name
  FROM neural.password_reset_logs l
  LEFT JOIN LATERAL (SELECT * FROM neural.admin_list_accounts() x
    WHERE x.uid=l.uid OR (l.uid IS NULL AND lower(x.email)=lower(l.email)) LIMIT 1) a ON true
  ORDER BY (l.status=ANY($1)) DESC,l.requested_at DESC LIMIT 100`,[OPEN_RESET_STATUSES]);
 return {rows:logs.rows.map(row=>({...row,actionable:OPEN_RESET_STATUSES.includes(row.status)}))};
}

async function ensurePasswordResetSchema(pool) {
 await pool.query(`CREATE TABLE IF NOT EXISTS neural.password_reset_logs(
  id bigserial PRIMARY KEY,email text NOT NULL,requested_at timestamptz NOT NULL DEFAULT now(),
  status text NOT NULL,detail text NOT NULL DEFAULT '',uid text)`);
}

export async function requestPasswordReset(pool,store,login,ip) {
 await ensurePasswordResetSchema(pool);
 const value=typeof login==='string'?login.trim().slice(0,200):'';
 if(!value)throw new ApiError(400,'invalid-argument','Kullanıcı adını veya kayıtlı e-postanı yaz.');
 if(!await store.reserve('password-reset-ip:'+ip,5)||!await store.reserve('password-reset-login:'+value.toLowerCase(),5))
  throw new ApiError(429,'resource-exhausted','Çok fazla talep gönderildi. Daha sonra yeniden dene.');
 const key=value.includes('@')?loginEmailKey(value):loginNameKey(value);
 const path=key?(value.includes('@')?'accountEmailAliases/':'accountUsernames/')+key:null;
 const fields=path?await store.get(path):null;
 const uid=str(fields,'owner');
 if(uid&&/^[A-Za-z0-9_-]{1,128}$/.test(uid)) {
  const pending=await pool.query("SELECT 1 FROM neural.password_reset_logs WHERE uid=$1 AND status='pending' LIMIT 1",[uid]);
  if(!pending.rowCount)await pool.query(
   "INSERT INTO neural.password_reset_logs(email,uid,status,detail) VALUES($1,$2,'pending','')",
   [value,uid]);
 } else await pool.query(
  "INSERT INTO neural.password_reset_logs(email,status,detail) VALUES($1,'pending','Hesap eşleşmedi; yönetici kimliği doğrulasın.')",
  [value]);
 // Do not reveal whether an account exists.
 return {ok:true};
}

export async function completePasswordReset(pool,authAdmin,id) {
 await ensurePasswordResetSchema(pool);
 if(!/^\d{1,18}$/.test(String(id)))throw new ApiError(400,'invalid-argument','İstek numarası geçersiz.');
 const result=await pool.query('SELECT uid,email FROM neural.password_reset_logs WHERE id=$1 AND status=ANY($2)',[id,OPEN_RESET_STATUSES]);
 const row=result.rows[0];
 if(!row)throw new ApiError(404,'not-found','Bekleyen istek bulunamadı.');
 let user;
 try {
  // Eski kayitlarda uid yoktur; giris e-postasindan (kayitli veya hesap kodu
  // e-postasi) hesap bulunur.
  user=row.uid?await authAdmin.getUser(row.uid):await authAdmin.getUserByEmail(String(row.email??'').trim().toLowerCase());
 } catch {throw new ApiError(404,'not-found','İstek hesabı bulunamadı. Kullanıcıdan uygulamadan yeniden talep göndermesini iste.');}
 // Geçici şifre yalnızca bu yanıtta döner; kayda ve loga yazılmaz.
 const temporaryPassword=randomBytes(9).toString('base64url');
 await authAdmin.updateUser(user.uid,{password:temporaryPassword});
 await authAdmin.setCustomUserClaims(user.uid,{...user.customClaims,passwordResetRequired:true,
  passwordResetExpires:Date.now()+TEMPORARY_PASSWORD_MS,passwordResetHash:passwordHash(temporaryPassword)});
 await pool.query("UPDATE neural.password_reset_logs SET status='completed',uid=$2,detail='temporary password issued' WHERE id=$1 AND status=ANY($3)",[id,user.uid,OPEN_RESET_STATUSES]);
 return {completed:true,uid:user.uid,temporaryPassword};
}

const TEMPORARY_PASSWORD_MS=30*60*1000;
const passwordHash=value=>createHash('sha256').update(value).digest('base64url');

/// Geçici şifreyle giren kullanıcının yeni şifresini sunucu yazar; işaret ancak bundan sonra kalkar.
export async function finishPasswordReset(authAdmin,auth,password,now=Date.now()){
 if(!(now-auth.authTime<300000))throw new ApiError(401,'unauthenticated','Güvenlik için yeniden giriş yap.');
 if(typeof password!=='string'||password.length<8||password.length>128)
  throw new ApiError(400,'invalid-argument','Şifre 8–128 karakter olmalı.');
 const user=await authAdmin.getUser(auth.uid);
 const {passwordResetRequired,passwordResetExpires,passwordResetHash,...claims}=user.customClaims??{};
 if(passwordResetRequired!==true)throw new ApiError(409,'failed-precondition','Bu hesapta geçici şifre yok.');
 // Süresi olmayan işaret eski 000000 onayından kalmadır; o da süresi dolmuş sayılır.
 if(!(now<passwordResetExpires))throw new ApiError(409,'failed-precondition','Geçici şifrenin süresi doldu. Yeniden sıfırlama talebi gönder.');
 if(passwordHash(password)===passwordResetHash)throw new ApiError(400,'invalid-argument','Yeni şifre geçici şifreyle aynı olamaz.');
 await authAdmin.updateUser(auth.uid,{password});
 await authAdmin.setCustomUserClaims(auth.uid,claims);
 return {ok:true};
}

/// Talebi reddeder: kayitta "Reddedildi" olarak kalir, sifre degismez.
export async function rejectPasswordReset(pool,id) {
 await ensurePasswordResetSchema(pool);
 if(!/^\d{1,18}$/.test(String(id)))throw new ApiError(400,'invalid-argument','İstek numarası geçersiz.');
 const result=await pool.query("UPDATE neural.password_reset_logs SET status='rejected',detail='yönetici reddetti' WHERE id=$1 AND status=ANY($2)",[id,OPEN_RESET_STATUSES]);
 if(!result.rowCount)throw new ApiError(404,'not-found','Bekleyen istek bulunamadı.');
 return {rejected:true};
}

/// Talebi panelden tamamen siler (ornek: kullanici sifresini hatirladi).
export async function deletePasswordReset(pool,id) {
 await ensurePasswordResetSchema(pool);
 if(!/^\d{1,18}$/.test(String(id)))throw new ApiError(400,'invalid-argument','İstek numarası geçersiz.');
 const result=await pool.query('DELETE FROM neural.password_reset_logs WHERE id=$1',[id]);
 if(!result.rowCount)throw new ApiError(404,'not-found','İstek bulunamadı.');
 return {deleted:true};
}

export async function purgeAccount(pool, firestore, auth, uid) {
 if(typeof uid!=='string'||! /^[A-Za-z0-9_-]{1,128}$/.test(uid))
  throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 // Önce giriş hesabı: bu adım hata verirse hiçbir veri silinmemiş olur ve yeniden denenebilir.
 try { await auth.deleteUser(uid); }
 catch (error) { if (error?.code !== 'auth/user-not-found') throw error; }
 const result=await pool.query('SELECT neural.purge_account($1) AS result',[uid]);
 // Asıl veri Postgres'te. Firestore'daki eski kopyanın temizliği başarısız olursa silme yarıda kalmaz.
 try {
  for (const path of [`accountLoginNames/${uid}`,`accountLoginEmails/${uid}`,
    `accountLoginCodes/${uid}`,`chatProfiles/${uid}`,`updateAccess/${uid}`]) await firestore.doc(path).delete();
  for (const collection of ['accountUsernames','accountEmailAliases','accountCodeAliases']) {
   const docs=await firestore.collection(collection).where('owner','==',uid).get();
   for (const doc of docs.docs) await doc.ref.delete();
  }
  await firestore.recursiveDelete(firestore.doc(`chatAccounts/${uid}`));
 } catch (error) { console.error(JSON.stringify({event:'firestore_cleanup_failed',code:error?.code??'unknown'})); }
 return {deleted:true,removed:result.rows[0]?.result??{}};
}


// --- Engelleme (ban) ---
// Engellenen hesap kapatilmaz, oturumu acik kalir. Engeli sunucu uygular
// (authenticateActive); Firestore'a dogrudan giden yollar bannedAccounts/{uid}
// belgesine bakar (firestore.rules, free-wakeup-worker). Kisi yalnizca kendi
// engel kaydini okuyabilir ve hesabini silebilir.
const UID_PATTERN=/^[A-Za-z0-9_-]{1,128}$/;
let banSchema=null;
export function ensureBanSchema(pool){
 banSchema??=pool.query(`CREATE TABLE IF NOT EXISTS neural.banned_accounts(
  uid text PRIMARY KEY,reason text NOT NULL DEFAULT '',banned_at timestamptz NOT NULL DEFAULT now(),
  until timestamptz,banned_by text)`)
  .catch(error=>{banSchema=null;throw error;});
 return banSchema;
}
export function resetBanSchemaForTest(){banSchema=null;}

/** Hesap silinmis veya engellenmis mi? Tek sorguyla okunur. */
export async function accountAccess(pool,uid){
 await ensureBanSchema(pool);
 const result=await pool.query(`SELECT EXISTS(SELECT 1 FROM neural.deleted_accounts WHERE uid=$1) AS deleted,
  EXISTS(SELECT 1 FROM neural.banned_accounts WHERE uid=$1 AND (until IS NULL OR until>now())) AS banned`,[uid]);
 const row=result.rows[0];
 return {deleted:row?.deleted===true,banned:row?.banned===true};
}

export async function listBans(pool){
 await ensureBanSchema(pool);
 const result=await pool.query(`SELECT b.uid,b.reason,b.banned_at,b.until,b.banned_by,a.username,a.display_name,a.email
  FROM neural.banned_accounts b
  LEFT JOIN LATERAL (SELECT * FROM neural.admin_list_accounts() x WHERE x.uid=b.uid LIMIT 1) a ON true
  WHERE b.until IS NULL OR b.until>now()
  ORDER BY b.banned_at DESC LIMIT 500`);
 return {rows:result.rows.map(row=>({
  uid:row.uid,reason:row.reason,bannedAt:row.banned_at,until:row.until??null,bannedBy:row.banned_by??null,
  username:row.username,displayName:row.display_name,email:row.email,
 }))};
}

/** Kisinin kendi engel kaydi. uid istekten degil, dogrulanmis oturumdan gelir. */
export async function banRecord(pool,uid){
 await ensureBanSchema(pool);
 const result=await pool.query('SELECT reason,until FROM neural.banned_accounts WHERE uid=$1 AND (until IS NULL OR until>now())',[uid]);
 const row=result.rows[0];
 return row?{banned:true,reason:row.reason,until:row.until??null}:{banned:false,reason:'',until:null};
}

/** Görevli, asıl yöneticinin süren banını değiştiremez ve kaldıramaz. */
async function assertNotFounderBan(pool,uid,founderUid){
 const result=await pool.query('SELECT banned_by FROM neural.banned_accounts WHERE uid=$1 AND (until IS NULL OR until>now())',[uid]);
 const row=result.rows[0];
 if(row&&(!row.banned_by||row.banned_by===founderUid))
  throw new ApiError(403,'permission-denied','Bu engeli yalnızca asıl yönetici değiştirebilir.');
}

export const BAN_HOURS=[1,24,168];

/** hours verilmezse ban kalıcıdır. staff verilirse işlemi yapan görevlidir. */
export async function banAccount(pool,firestore,uid,reason,adminUid,{hours=null,staff=null}={}){
 if(typeof uid!=='string'||!UID_PATTERN.test(uid))throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 if(adminUid&&uid===adminUid)throw new ApiError(400,'invalid-argument','Yönetici hesabı engellenemez.');
 const text=typeof reason==='string'?reason.trim():'';
 if(text.length>200)throw new ApiError(400,'invalid-argument','Engelleme sebebi en fazla 200 karakter olabilir.');
 if(hours!==null&&!BAN_HOURS.includes(hours))throw new ApiError(400,'invalid-argument','Askı süresi geçersiz.');
 await ensureBanSchema(pool);
 if(staff)await assertNotFounderBan(pool,uid,adminUid);
 const until=hours===null?null:new Date(Date.now()+hours*3600000);
 await pool.query(`INSERT INTO neural.banned_accounts(uid,reason,until,banned_by) VALUES($1,$2,$3,$4)
  ON CONFLICT(uid) DO UPDATE SET reason=EXCLUDED.reason,until=EXCLUDED.until,banned_by=EXCLUDED.banned_by,banned_at=now()`,
  [uid,text,until,staff??adminUid??null]);
 // Yazilamazsa hata doner; sunucu engeli yine gecerlidir, islem yeniden denenir.
 await firestore.doc('bannedAccounts/'+uid).set({bannedAt:new Date(),until});
 return {banned:true};
}

export async function unbanAccount(pool,auth,firestore,uid,{founderUid=null}={}){
 if(typeof uid!=='string'||!UID_PATTERN.test(uid))throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 await ensureBanSchema(pool);
 // founderUid yalnızca işlemi görevli yapıyorsa verilir.
 if(founderUid)await assertNotFounderBan(pool,uid,founderUid);
 // Once Firestore isareti: hata olursa hesap listede kalir ve yeniden denenebilir.
 await firestore.doc('bannedAccounts/'+uid).delete();
 const result=await pool.query('DELETE FROM neural.banned_accounts WHERE uid=$1',[uid]);
 if(!result.rowCount)throw new ApiError(404,'not-found','Bu hesap engelli listesinde yok.');
 // Eski surumde devre disi birakilan hesaplar yeniden acilir.
 try { await auth.updateUser(uid,{disabled:false}); }
 catch (error) { if (error?.code !== 'auth/user-not-found') throw error; }
 return {unbanned:true};
}

// --- Kullanicinin kendi istekleri: hesap silme ve sikayet ---
export async function deleteOwnAccount(pool,firestore,authAdmin,auth,adminUid,now=Date.now()){
 if(auth.uid===adminUid)throw new ApiError(400,'invalid-argument','Yönetici hesabı uygulamadan silinemez.');
 // Sifreli hesapta silme yalnizca yeni girisle kabul edilir.
 if(auth.email&&!(now-auth.authTime<300000))throw new ApiError(401,'unauthenticated','Güvenlik için şifreni yeniden gir.');
 return purgeAccount(pool,firestore,authAdmin,auth.uid);
}

export async function reportAbuse(pool,store,auth,body){
 const chatId=body?.chatId,reason=typeof body?.reason==='string'?body.reason.trim().slice(0,500):'';
 if(typeof chatId!=='string'||!UID_PATTERN.test(chatId)||!reason)
  throw new ApiError(400,'invalid-argument','Şikâyet sebebini yaz.');
 const members=memberList(await store.get('chats/'+chatId));
 if(!members.includes(auth.uid))throw new ApiError(403,'permission-denied','Bu sohbeti şikâyet edemezsin.');
 // İstemciden mesaj kabul edilmez: kanıtı sunucu kendisi okur.
 const messages=await store.lastMessages(chatId);
 await pool.query('INSERT INTO neural.abuse_reports(reporter,chat_id,members,reason,messages) VALUES($1,$2,$3,$4,$5::jsonb)',
  [auth.uid,chatId,members.join(','),reason,JSON.stringify(messages)]);
 console.log(JSON.stringify({event:'abuse_report'}));
 return {ok:true};
}

// Tablo sql/019_abuse_report_messages.sql ile kurulur.
/** uid verilirse yalnızca o hesabın şikâyet edildiği kayıtlar döner. */
export async function listReports(pool,uid=null){
 if(uid!==null&&!UID_PATTERN.test(uid))throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 const result=await pool.query(`SELECT id,reporter,chat_id,members,reason,reported_at,closed_at,messages FROM neural.abuse_reports
  WHERE reported_at>now()-interval '90 days'
   AND ($1::text IS NULL OR ($1=ANY(string_to_array(members,',')) AND reporter<>$1))
  ORDER BY (closed_at IS NULL) DESC,reported_at DESC LIMIT 200`,[uid]);
 const uids=[...new Set(result.rows.flatMap(row=>[row.reporter,...row.members.split(','),...row.messages.map(m=>m.sender)]))];
 const names=new Map();
 if(uids.length){
  const accounts=await pool.query('SELECT uid,username,display_name FROM neural.admin_list_accounts() WHERE uid=ANY($1)',[uids]);
  for(const a of accounts.rows)names.set(a.uid,a.username||a.display_name||a.uid);
 }
 const person=id=>({uid:id,name:names.get(id)??id});
 return {rows:result.rows.map(row=>({
  id:row.id,chatId:row.chat_id,reason:row.reason,reportedAt:row.reported_at,closedAt:row.closed_at,
  reporter:person(row.reporter),
  targets:row.members.split(',').filter(id=>id&&id!==row.reporter).map(person),
  messages:row.messages.map(m=>({...person(m.sender),text:m.text,sentAt:m.sentAt})),
 }))};
}

export async function closeReport(pool,id){
 if(!/^\d{1,18}$/.test(String(id)))throw new ApiError(400,'invalid-argument','Şikâyet numarası geçersiz.');
 const result=await pool.query('UPDATE neural.abuse_reports SET closed_at=now() WHERE id=$1 AND closed_at IS NULL',[id]);
 if(!result.rowCount)throw new ApiError(404,'not-found','Açık şikâyet bulunamadı.');
 return {closed:true};
}

/** 90 günü dolan şikâyetler saklanan mesajlarıyla birlikte silinir. */
export async function pruneReports(pool){
 await pool.query("DELETE FROM neural.abuse_reports WHERE reported_at<now()-interval '90 days'");
}
