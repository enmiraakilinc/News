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

