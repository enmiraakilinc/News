// Uygulama içi yönetim: yetkiler, kullanıcı listesi, şikâyet, engelleme, fotoğraf ve grup işlemleri.
// Asıl yönetici NEURAL_ADMIN_UID'dir; yetkiyi yalnızca o verir veya geri alır.
import {ApiError} from './access.mjs';
import {listAccounts,listBans,banAccount,unbanAccount,listReports,closeReport} from './admin_accounts.mjs';

export const STAFF_PERMS=['viewUsers','viewReports','banUsers','viewGroups','viewGroupMembers','timeoutGroup'];
// Web paneli izinleri: webPanel yalnızca giriş hakkıdır, bölümler ayrıca seçilir.
export const PANEL_PERMS=['webPanel','panel.reports.view','panel.reports.manage','panel.bans.view','panel.bans.manage',
 'panel.accounts.view','panel.resets.view','panel.resets.manage','panel.releases.view'];
const ALL_PERMS=[...STAFF_PERMS,...PANEL_PERMS];
// Listede olmayan her panel adresi yalnızca asıl yöneticiye açıktır.
const PANEL_ROUTES={
 'GET bans':'panel.bans.view','POST accounts/ban':'panel.bans.manage','POST accounts/unban':'panel.bans.manage',
 'GET releases':'panel.releases.view','GET logs':'panel.accounts.view',
 'GET password-reset-logs':'panel.resets.view','POST password-reset-reject':'panel.resets.manage',
 'POST password-reset-delete':'panel.resets.manage',
 'GET reports':'panel.reports.view','POST reports/close':'panel.reports.manage',
};
const UID_PATTERN=/^[A-Za-z0-9_-]{1,128}$/;
const TIMEOUT_HOURS=[1,24,168];
const denied=()=>new ApiError(403,'permission-denied','Bu işlem için yetkin yok.');
const invalid=message=>new ApiError(400,'invalid-argument',message);

let schema=null;
function ensureStaffSchema(pool){
 schema??=pool.query(`CREATE TABLE IF NOT EXISTS neural.admin_staff(
  uid text PRIMARY KEY,perms text[] NOT NULL,granted_at timestamptz NOT NULL DEFAULT now())`)
  .catch(error=>{schema=null;throw error;});
 return schema;
}
export function resetStaffSchemaForTest(){schema=null;}

async function permsOf(pool,uid){
 await ensureStaffSchema(pool);
 const result=await pool.query('SELECT perms FROM neural.admin_staff WHERE uid=$1',[uid]);
 return (result.rows[0]?.perms??[]).filter(p=>ALL_PERMS.includes(p));
}

/** perms yalnızca uygulama içi yetkilerdir; panel ayrı alanda döner. */
export async function accountMe(pool,auth,adminUid){
 if(!auth.uid)return {admin:false,perms:[],panel:false};
 const admin=auth.uid===adminUid;
 const perms=admin?ALL_PERMS:await permsOf(pool,auth.uid);
 return {admin,perms:perms.filter(p=>STAFF_PERMS.includes(p)),panel:perms.includes('webPanel')};
}

/** Panele giriş hakkı. Her istekte veritabanından okunur; geri alınan yetki hemen düşer. */
export async function panelActor(pool,uid,adminUid){
 if(uid===null||uid===adminUid)return {uid:adminUid,founder:true,perms:PANEL_PERMS};
 const perms=(await permsOf(pool,uid)).filter(p=>PANEL_PERMS.includes(p));
 if(!perms.includes('webPanel'))throw denied();
 return {uid,founder:false,perms};
}

export function assertPanelRoute(actor,method,route){
 if(actor.founder||method==='GET'&&route==='session')return;
 const need=PANEL_ROUTES[method+' '+route];
 if(!need||!actor.perms.includes(need))throw denied();
}

async function users(pool,founder,adminUid){
 await ensureStaffSchema(pool);
 const [accounts,bans,staff,hiddenPhotos]=await Promise.all([listAccounts(pool),listBans(pool),
  pool.query('SELECT uid,perms FROM neural.admin_staff'),pool.query('SELECT uid FROM neural.admin_hidden_photos()')]);
 const banned=new Map(bans.rows.map(row=>[row.uid,row]));
 const perms=new Map(staff.rows.map(row=>[row.uid,row.perms]));
 const hidden=new Set(hiddenPhotos.rows.map(row=>row.uid));
 return {rows:accounts.rows.map(row=>{
  const ban=banned.get(row.uid);
  return {
   uid:row.uid,username:row.username,displayName:row.displayName,status:row.status,
   banned:!!ban,banReason:ban?.reason??'',banUntil:ban?.until??null,
   banLocked:!!ban&&!founder&&(!ban.bannedBy||ban.bannedBy===adminUid),
   photoHidden:hidden.has(row.uid),founder:row.uid===adminUid,staff:perms.has(row.uid),
   // E-posta ve yetki ayrıntısı yalnızca asıl yöneticiye gider.
   ...(founder?{email:row.email,perms:perms.get(row.uid)??[]}:{}),
  };
 })};
}

async function setStaff(pool,body,adminUid){
 const {uid,perms}=body??{};
 if(typeof uid!=='string'||!UID_PATTERN.test(uid)||!Array.isArray(perms)||perms.some(p=>!ALL_PERMS.includes(p)))
  throw invalid('Yetki isteği geçersiz.');
 if(uid===adminUid)throw invalid('Asıl yöneticinin yetkileri değiştirilemez.');
 const next=new Set(perms);
 if(next.has('banUsers'))next.add('viewReports');
 if(next.has('viewGroupMembers')||next.has('timeoutGroup'))next.add('viewGroups');
 // Giriş izni olmadan panel bölümü saklanmaz; değiştirme izni görmeyi de gerektirir.
 for(const p of next){
  if(p.startsWith('panel.')&&!next.has('webPanel'))next.delete(p);
  else if(p.endsWith('.manage'))next.add(p.replace(/manage$/,'view'));
 }
 await ensureStaffSchema(pool);
 if(!next.size)await pool.query('DELETE FROM neural.admin_staff WHERE uid=$1',[uid]);
 else await pool.query(`INSERT INTO neural.admin_staff(uid,perms) VALUES($1,$2)
  ON CONFLICT(uid) DO UPDATE SET perms=EXCLUDED.perms,granted_at=now()`,[uid,[...next]]);
 return {perms:[...next]};
}

async function groups(pool,withMembers){
 const [list,timeouts]=await Promise.all([
  pool.query('SELECT id,title,members,names FROM neural.admin_list_groups()'),
  pool.query('SELECT chat_id,until FROM neural.group_timeouts WHERE until>now()')]);
 const until=new Map(timeouts.rows.map(row=>[row.chat_id,row.until]));
 return {rows:list.rows.map(row=>({
  id:row.id,title:row.title??'',count:row.members.length,until:until.get(row.id)??null,
  ...(withMembers?{members:row.members.map(uid=>({uid,name:row.names[uid]??uid}))}:{}),
 }))};
}

/** hours 0 ise timeout kaldırılır. Firestore işareti eski istemci yolunu kapatır. */
async function groupTimeout(pool,firestore,body){
 const {chatId,hours}=body??{};
 if(typeof chatId!=='string'||!UID_PATTERN.test(chatId)||hours!==0&&!TIMEOUT_HOURS.includes(hours))
  throw invalid('Timeout isteği geçersiz.');
 if(!hours){
  await firestore.doc('groupTimeouts/'+chatId).delete();
  await pool.query('DELETE FROM neural.group_timeouts WHERE chat_id=$1',[chatId]);
  return {until:null};
 }
 const until=new Date(Date.now()+hours*3600000);
 await pool.query(`INSERT INTO neural.group_timeouts(chat_id,until) VALUES($1,$2)
  ON CONFLICT(chat_id) DO UPDATE SET until=EXCLUDED.until`,[chatId,until]);
 await firestore.doc('groupTimeouts/'+chatId).set({until});
 return {until};
}

/** Süresi dolmamış timeout'lu gruba yeni mesaj, düzenleme ve tepki yazılamaz. */
export async function assertGroupsOpen(pool,body){
 const chats=new Set();
 for(const op of Array.isArray(body?.operations)?body.operations:[]){
  const match=/^chats\/([^/]+)\/messages\/[^/]+$/.exec(op?.path??'');
  if(match&&op.type!=='delete'&&Object.keys(op.fields??{}).some(k=>/^(text|sentAt|reactions)(\.|$)/.test(k)))chats.add(match[1]);
 }
 if(!chats.size)return;
 let result;
 try{result=await pool.query('SELECT 1 FROM neural.group_timeouts WHERE chat_id=ANY($1) AND until>now() LIMIT 1',[[...chats]]);}
 // sql/023 henüz uygulanmadıysa mesajlaşma durmasın.
 catch(error){if(error?.code==='42P01')return;throw error;}
 if(result.rows.length)throw new ApiError(403,'permission-denied','Bu grup geçici olarak mesaja kapatıldı.');
}

/** /account/admin/<action> istekleri. Her işlemin yetkisi burada denetlenir. */
export async function adminAction(action,{pool,authAdmin,firestore,auth,adminUid,body}){
 if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
 const founder=auth.uid===adminUid;
 const perms=founder?STAFF_PERMS:await permsOf(pool,auth.uid);
 const need=perm=>{if(!perms.includes(perm))throw denied();};
 // Yetkili, kendisinin veya asıl yöneticinin içinde olduğu şikâyeti göremez.
 const hidden=uids=>!founder&&uids.some(id=>id===auth.uid||id===adminUid);
 // Ceza hedefi: kimse kendine veya asıl yöneticiye, görevli de başka görevliye işlem yapamaz.
 const target=async uid=>{
  if(typeof uid!=='string'||!UID_PATTERN.test(uid))throw invalid('Geçersiz hesap UID.');
  if(uid===auth.uid)throw invalid('Kendi hesabına işlem yapamazsın.');
  if(uid===adminUid)throw invalid('Yönetici hesabına işlem yapılamaz.');
  if(!founder&&(await permsOf(pool,uid)).length)throw denied();
 };
 if(action==='users'){need('viewUsers');return users(pool,founder,adminUid);}
 if(action==='reports'){
  need('viewReports');
  const {rows}=await listReports(pool);
  return {rows:rows.filter(r=>!hidden([r.reporter.uid,...r.targets.map(t=>t.uid)]))};
 }
 if(action==='reports/close'){
  need('viewReports');
  if(!founder&&/^\d{1,18}$/.test(String(body?.id))){
   const found=await pool.query('SELECT reporter,members FROM neural.abuse_reports WHERE id=$1',[body.id]);
   if(found.rows[0]&&hidden([found.rows[0].reporter,...found.rows[0].members.split(',')]))throw denied();
  }
  return closeReport(pool,body?.id);
 }
 if(action==='ban'){
  need('banUsers');
  await target(body?.uid);
  if(typeof body.reason!=='string'||!body.reason.trim())throw invalid('Engelleme sebebini seç.');
  return banAccount(pool,firestore,body.uid,body.reason,adminUid,{hours:body.hours??null,staff:founder?null:auth.uid});
 }
 if(action==='unban'){
  need('banUsers');
  return unbanAccount(pool,authAdmin,firestore,body?.uid,{founderUid:founder?null:adminUid});
 }
 if(action==='photo'){
  need('banUsers');
  await target(body?.uid);
  if(typeof body.hidden!=='boolean')throw invalid('Fotoğraf isteği geçersiz.');
  const result=await pool.query('SELECT neural.admin_set_photo_hidden($1,$2) AS ok',[body.uid,body.hidden]);
  if(!result.rows[0]?.ok)throw new ApiError(404,'not-found','Bu hesabın profili yok.');
  return {hidden:body.hidden};
 }
 if(action==='groups'){need('viewGroups');return groups(pool,perms.includes('viewGroupMembers'));}
 if(action==='group-timeout'){need('timeoutGroup');return groupTimeout(pool,firestore,body);}
 if(action==='group-remove'){
  need('banUsers');
  await target(body?.uid);
  const chatId=body.chatId??null;
  if(chatId!==null&&(typeof chatId!=='string'||!UID_PATTERN.test(chatId)))throw invalid('Grup geçersiz.');
  const result=await pool.query('SELECT neural.admin_remove_from_groups($1,$2) AS count',[body.uid,chatId]);
  return {removed:result.rows[0]?.count??0};
 }
 if(action==='staff'){if(!founder)throw denied();return setStaff(pool,body,adminUid);}
 throw new ApiError(404,'not-found','Bu adres bulunamadı.');
}
