import {ApiError} from './access.mjs';
import {loginNameKey,loginEmailKey} from './services.mjs';
import {str} from './service_store.mjs';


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
 await authAdmin.updateUser(user.uid,{password:'000000'});
 await authAdmin.setCustomUserClaims(user.uid,{...user.customClaims,passwordResetRequired:true});
 await pool.query("UPDATE neural.password_reset_logs SET status='completed',uid=$2,detail='temporary password issued' WHERE id=$1 AND status=ANY($3)",[id,user.uid,OPEN_RESET_STATUSES]);
 return {completed:true,uid:user.uid};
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
 const result=await pool.query('SELECT neural.purge_account($1) AS result',[uid]);
 const owned = [
  `accountLoginNames/${uid}`,`accountLoginEmails/${uid}`,
  `accountLoginCodes/${uid}`,`chatProfiles/${uid}`,
  `updateAccess/${uid}`
 ];
 for (const path of owned) {
  try { await firestore.doc(path).delete(); } catch (error) {
   if (error?.code !== 5 && error?.code !== 'not-found') throw error;
  }
 }
 for (const collection of ['accountUsernames','accountEmailAliases','accountCodeAliases']) {
  const docs=await firestore.collection(collection).where('owner','==',uid).get();
  for (const doc of docs.docs) await doc.ref.delete();
 }
 try { await firestore.recursiveDelete(firestore.doc(`chatAccounts/${uid}`)); }
 catch (error) { if (error?.code !== 5 && error?.code !== 'not-found') throw error; }
 try { await auth.deleteUser(uid); }
 catch (error) { if (error?.code !== 'auth/user-not-found') throw error; }
 return {deleted:true,removed:result.rows[0]?.result??{}};
}


// --- Engelleme (ban) ---
// Engellenen hesap: sunucu API'si istekleri reddeder (authenticateActive), Firebase
// hesabi devre disi birakilir ve acik oturumlarin yenileme anahtarlari iptal edilir.
// Hesap ve verileri silinmez; engel kaldirilinca hesap eskisi gibi kullanilir.
const UID_PATTERN=/^[A-Za-z0-9_-]{1,128}$/;
let banSchema=null;
export function ensureBanSchema(pool){
 banSchema??=pool.query(`CREATE TABLE IF NOT EXISTS neural.banned_accounts(
  uid text PRIMARY KEY,reason text NOT NULL DEFAULT '',banned_at timestamptz NOT NULL DEFAULT now())`)
  .catch(error=>{banSchema=null;throw error;});
 return banSchema;
}
export function resetBanSchemaForTest(){banSchema=null;}

/** Hesap silinmis veya engellenmis mi? Tek sorguyla okunur. */
export async function accountAccess(pool,uid){
 await ensureBanSchema(pool);
 const result=await pool.query(`SELECT EXISTS(SELECT 1 FROM neural.deleted_accounts WHERE uid=$1) AS deleted,
  EXISTS(SELECT 1 FROM neural.banned_accounts WHERE uid=$1) AS banned`,[uid]);
 return {deleted:result.rows[0]?.deleted===true,banned:result.rows[0]?.banned===true};
}

export async function listBans(pool){
 await ensureBanSchema(pool);
 const result=await pool.query(`SELECT b.uid,b.reason,b.banned_at,a.username,a.display_name,a.email
  FROM neural.banned_accounts b
  LEFT JOIN LATERAL (SELECT * FROM neural.admin_list_accounts() x WHERE x.uid=b.uid LIMIT 1) a ON true
  ORDER BY b.banned_at DESC LIMIT 500`);
 return {rows:result.rows.map(row=>({
  uid:row.uid,reason:row.reason,bannedAt:row.banned_at,
  username:row.username,displayName:row.display_name,email:row.email,
 }))};
}

export async function banAccount(pool,auth,uid,reason,adminUid){
 if(typeof uid!=='string'||!UID_PATTERN.test(uid))throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 if(adminUid&&uid===adminUid)throw new ApiError(400,'invalid-argument','Yönetici hesabı engellenemez.');
 const text=typeof reason==='string'?reason.trim():'';
 if(text.length>200)throw new ApiError(400,'invalid-argument','Engelleme sebebi en fazla 200 karakter olabilir.');
 await ensureBanSchema(pool);
 await pool.query(`INSERT INTO neural.banned_accounts(uid,reason) VALUES($1,$2)
  ON CONFLICT(uid) DO UPDATE SET reason=EXCLUDED.reason`,[uid,text]);
 try {
  await auth.updateUser(uid,{disabled:true});
  await auth.revokeRefreshTokens(uid);
 } catch (error) { if (error?.code !== 'auth/user-not-found') throw error; }
 return {banned:true};
}

export async function unbanAccount(pool,auth,uid){
 if(typeof uid!=='string'||!UID_PATTERN.test(uid))throw new ApiError(400,'invalid-argument','Geçersiz hesap UID.');
 await ensureBanSchema(pool);
 const result=await pool.query('DELETE FROM neural.banned_accounts WHERE uid=$1',[uid]);
 if(!result.rowCount)throw new ApiError(404,'not-found','Bu hesap engelli listesinde yok.');
 try { await auth.updateUser(uid,{disabled:false}); }
 catch (error) { if (error?.code !== 'auth/user-not-found') throw error; }
 return {unbanned:true};
}
