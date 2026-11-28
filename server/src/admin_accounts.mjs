import {ApiError} from './access.mjs';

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
 await pool.query(`CREATE TABLE IF NOT EXISTS neural.password_reset_logs(
  id bigserial PRIMARY KEY,email text NOT NULL,requested_at timestamptz NOT NULL DEFAULT now(),
  status text NOT NULL,detail text NOT NULL DEFAULT '')`);
 const logs=await pool.query('SELECT email,requested_at,status,detail FROM neural.password_reset_logs ORDER BY requested_at DESC LIMIT 100');
 return {rows:logs.rows};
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
