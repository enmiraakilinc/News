import {ApiError} from './access.mjs';
import {loginNameKey,loginEmailKey} from './services.mjs';
import {str} from './service_store.mjs';

export const DEFNE_UID = 'bTEddQwFEFO5nTmg5Mfs4EqXx1j2';

export async function listAccounts(pool) {
 const result = await pool.query(`
  WITH account_uids AS (
   SELECT document_id AS uid FROM neural.documents WHERE collection_id IN
    ('accountLoginNames','accountLoginEmails','accountLoginCodes','chatProfiles') AND parent_path=collection_id
   UNION
   SELECT document #>> '{fields,owner,stringValue}' AS uid FROM neural.documents
    WHERE collection_id IN ('accountUsernames','accountEmailAliases','accountCodeAliases')
     AND document #>> '{fields,owner,stringValue}' IS NOT NULL
  )
  SELECT u.uid,
   names.document #>> '{fields,name,stringValue}' AS username,
   profiles.document #>> '{fields,name,stringValue}' AS display_name,
   emails.document #>> '{fields,email,stringValue}' AS email,
   COALESCE((presence.document #>> '{fields,online,booleanValue}')::boolean,false) AS online,
   presence.document #>> '{fields,lastSeenAt,timestampValue}' AS last_seen_at,
   presence.document #>> '{fields,game,stringValue}' AS activity
  FROM account_uids u
  LEFT JOIN neural.documents names ON names.path='accountLoginNames/'||u.uid
  LEFT JOIN neural.documents profiles ON profiles.path='chatProfiles/'||u.uid
  LEFT JOIN neural.documents emails ON emails.path='accountLoginEmails/'||u.uid
  LEFT JOIN neural.documents presence ON presence.path='chatAccounts/'||u.uid||'/presence/status'
  WHERE NOT EXISTS(SELECT 1 FROM neural.deleted_accounts d WHERE d.uid=u.uid)
  ORDER BY username NULLS LAST, display_name NULLS LAST, u.uid
  LIMIT 1000`);
 return {rows:result.rows.map(row=>({
  uid:row.uid,username:row.username,displayName:row.display_name,email:row.email,
  status:row.online?'Çevrimiçi':'Çevrimdışı',lastSeenAt:row.last_seen_at,activity:row.activity
 }))};
}

export async function listPasswordResetLogs(pool) {
 await ensurePasswordResetSchema(pool);
 const logs=await pool.query(`SELECT l.id,l.uid,l.email,l.requested_at,l.status,l.detail,
   n.document #>> '{fields,name,stringValue}' AS username,
   p.document #>> '{fields,name,stringValue}' AS display_name
  FROM neural.password_reset_logs l
  LEFT JOIN neural.documents n ON n.path='accountLoginNames/'||l.uid
  LEFT JOIN neural.documents p ON p.path='chatProfiles/'||l.uid
  ORDER BY (l.status='pending') DESC,l.requested_at DESC LIMIT 100`);
 return {rows:logs.rows};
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
 const result=await pool.query("SELECT uid FROM neural.password_reset_logs WHERE id=$1 AND status='pending'",[id]);
 const uid=result.rows[0]?.uid;
 if(!uid)throw new ApiError(404,'not-found','Bekleyen istek bulunamadı.');
 let user;
 try {user=await authAdmin.getUser(uid);} catch {throw new ApiError(404,'not-found','İstek hesabı bulunamadı.');}
 await authAdmin.updateUser(uid,{password:'000000'});
 await authAdmin.setCustomUserClaims(uid,{...user.customClaims,passwordResetRequired:true});
 await pool.query("UPDATE neural.password_reset_logs SET status='completed',detail='temporary password issued' WHERE id=$1 AND status='pending'",[id]);
 return {completed:true,uid};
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

export async function purgeDefne(pool, firestore, auth) {
 return purgeAccount(pool,firestore,auth,DEFNE_UID);
}

export function validatePurgeTarget(uid) {
 if(uid!==DEFNE_UID) throw new ApiError(400,'invalid-argument','Bu işlem yalnızca onaylanmış hedef hesap için kullanılabilir.');
}
