// HTTP kapısıdır. Yönetim paneli ve hesap işlemleri buradan açılır.
// Saat (Huawei Watch Fit 2) istemcisi için ayrılan genişleme sınırı: docs/WATCH_MODULE.md
import {readFileSync} from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {privateUpdate,listReleases,activateRelease,releaseNotes} from './updates.mjs';
import {listRecipients,sendAdminMessage} from './admin_message.mjs';
import {mediaBinary} from './media_binary.mjs';
import {recordPresence} from './presence.mjs';
import {authenticateLegacyWake} from './legacy_wake.mjs';
import {Services} from './services.mjs';
import {WatchDelta,affectsWatch} from './watch_delta.mjs';
import {commit} from './commit.mjs';
import {storageStatus} from './storage.mjs';
import http from 'node:http';
import {createHash} from 'node:crypto';
import {initializeApp} from 'firebase-admin/app';
import {getAuth} from 'firebase-admin/auth';
import {getFirestore} from 'firebase-admin/firestore';
import pg from 'pg';
import {ApiError,docPath,mediaPaths} from './access.mjs';
import {authenticate} from './auth.mjs';
import {compileQuery} from './query.mjs';
import {AdminPanelAuth,cookieValue,sessionCookie,clearedSessionCookie,ADMIN_COOKIE} from './admin_session.mjs';
import {listAccounts,listPasswordResetLogs,requestPasswordReset,completePasswordReset,finishPasswordReset,rejectPasswordReset,deletePasswordReset,purgeAccount,accountAccess,banRecord,listBans,banAccount,unbanAccount,deleteOwnAccount,reportAbuse,listReports,closeReport,pruneReports} from './admin_accounts.mjs';
import {turnServers,turnUsage} from './turn.mjs';
import {accountMe,adminAction,assertGroupsOpen,panelActor,assertPanelRoute} from './admin_staff.mjs';
import {createNewsFeed} from './news.mjs';
import {dbSsl} from './db_ssl.mjs';
import {gzipSync} from 'node:zlib';
function loadEnv(){
 try{
  const file=readFileSync(new URL('../../.env',import.meta.url),'utf8');
  for(const line of file.split('\n')){
   const trimmed=line.trim();
   if(!trimmed||trimmed.startsWith('#')||!trimmed.includes('='))continue;
   const index=trimmed.indexOf('=');
   const key=trimmed.slice(0,index).trim();
   if(!key||process.env[key])continue;
   process.env[key]=trimmed.slice(index+1).trim().replace(/^['"]|['"]$/g,'');
  }
 }catch{}
}
loadEnv();
initializeApp({projectId:process.env.FIREBASE_PROJECT_ID});
// PGPORT ve PGPASSWORD'u pg kendisi okur.
const pool=new pg.Pool({host:process.env.PGHOST||'/var/run/postgresql',database:process.env.PGDATABASE||'neural_haber',user:process.env.PGUSER||'neural_api',ssl:dbSsl(),keepAlive:true,max:Number(process.env.NEURAL_DB_POOL)||8,statement_timeout:10000,idle_in_transaction_session_timeout:10000});
// Uzak sunucu boştaki bağlantıyı kapatırsa süreç düşmesin; havuz yenisini açar.
pool.on('error',error=>console.error(JSON.stringify({event:'database_idle_connection_failed',code:String(error.code??'unknown').slice(0,50)})));
// 127.0.0.1 dışında dinlemek, önde nginx yerine barındırıcının vekil sunucusu var demektir.
const listenHost=process.env.NEURAL_LISTEN_HOST||'127.0.0.1';
// allowBanned yalnizca engelli kisinin kendi kaydi ve hesap silme icindir.
async function authenticateActive(request,{allowReset=false,allowBanned=false}={}){
 const auth=await authenticate(request);
 const access=auth.uid?await accountAccess(pool,auth.uid):{};
 if(access.deleted)throw new ApiError(401,'unauthenticated','Bu hesap kullanıma kapatılmış.');
 if(access.banned&&!allowBanned)throw new ApiError(401,'unauthenticated','Hesabın engellendi');
 // Engelli kisi yeni sifre belirleyemez; bu sart onun iki ucunu kilitlememeli.
 if(auth.resetRequired&&!allowReset&&!access.banned)throw new ApiError(403,'permission-denied','Devam etmek için önce yeni şifre belirle.');
 return auth;
}
const panelAuth=new AdminPanelAuth(pool,process.env.NEURAL_PANEL_PASS);
const subscriptions=new Set(),buckets=new Map();
const services=new Services(pool,{isBanned:async uid=>(await accountAccess(pool,uid)).banned});
let scheduling=false;
let lastExpiryPrune=0;
// Engellenen hesabın açık canlı izlemeleri hemen kapanır.
function dropSubscriptions(uid){for(const s of subscriptions)if(s.uid===uid)s.end();}
const scheduleTimer=setInterval(async()=>{
 if(scheduling)return;scheduling=true;
 try{
  await ready();
  if(primary){
   await services.scheduled();
   if(Date.now()-lastExpiryPrune>=10*60*1000){
    lastExpiryPrune=Date.now();
    try{await pool.query('SELECT neural.prune_expired(500)');}
    catch(error){console.error(JSON.stringify({event:'media_expiry_prune_failed',code:String(error.code??'unknown').slice(0,50)}));}
    try{await pruneReports(pool);}
    catch(error){console.error(JSON.stringify({event:'report_prune_failed',code:String(error.code??'unknown').slice(0,50)}));}
   }
  }
 }
 catch{console.error(JSON.stringify({event:'schedule_check_failed'}));}
 finally{scheduling=false;}
},15000);
scheduleTimer.unref();
let readyUntil=0,primary=false;
async function ready(){
 if(Date.now()<readyUntil)return;
 const mode=await pool.query("SELECT value FROM neural.settings WHERE key='primary_writes'");
 primary=mode.rows[0]?.value===true;
 if(primary){readyUntil=Date.now()+1000;return;}
 const r=await pool.query('SELECT count(*) FILTER(WHERE collection_id<>\'__bridge_heartbeat\')::int AS total,count(*) FILTER(WHERE NOT ready)::int AS pending,COALESCE(bool_or(collection_id=\'__bridge_heartbeat\' AND updated_at>now()-interval \'45 seconds\'),false) AS alive FROM neural.sync_state');
 if(r.rows[0].total<30||r.rows[0].pending||!r.rows[0].alive)throw new ApiError(503,'unavailable','Sunucu hazırlanıyor. Biraz sonra yeniden dene.');
 readyUntil=Date.now()+1000;
}
async function withUser(uid,fn) {
 const db=await pool.connect();
 try {
  await db.query('BEGIN READ ONLY');
  await db.query("SELECT set_config('neural.uid',$1,true)",[uid]);
  const result=await fn(db);await db.query('COMMIT');return result;
 }catch(e){await db.query('ROLLBACK');throw e;}finally{db.release();}
}
async function read(body,auth) {
 await ready();
 if(body.kind==='documents'){
  const paths=mediaPaths(body.paths);
  const r=await withUser(auth.uid,db=>db.query('SELECT path,document,revision::text AS version FROM neural.documents WHERE path=ANY($1::text[])',[paths]));
  return {rows:r.rows};
 }
 if(body.kind==='document'){
  const path=docPath(body.path);
  const r=await withUser(auth.uid,db=>db.query('SELECT path,document,revision::text AS version FROM neural.documents WHERE path=$1',[path]));
  return {row:r.rows[0]??null};
 }
 const sql=compileQuery(body.query,auth.uid,{count:body.kind==='count'});
 const r=await withUser(auth.uid,db=>db.query(sql));
 return body.kind==='count'?{count:r.rows[0].count}:{rows:body.query.limitToLast?r.rows.reverse():r.rows};
}
function send(response,status,body) {
 let data=JSON.stringify(body)??'';
 const headers={'content-type':'application/json; charset=utf-8','cache-control':response.getHeader('cache-control')??'no-store','x-content-type-options':'nosniff'};
 // Oracle'da sıkıştırmayı nginx yapar; nginx yoksa NEURAL_GZIP=1 ile burada yapılır.
 if(process.env.NEURAL_GZIP==='1'&&data.length>=1024&&/\bgzip\b/.test(response.req.headers['accept-encoding']??'')){
  data=gzipSync(data);headers['content-encoding']='gzip';headers.vary='accept-encoding';
 }
 // nginx gzip_min_length yalnızca content-length varsa işler.
 response.writeHead(status,{...headers,'content-length':Buffer.byteLength(data)});
 response.end(data);
}
function errorBody(e) {return {error:{code:e instanceof ApiError?e.code:'unavailable',message:e instanceof ApiError?e.message:'İşlem şu anda tamamlanamıyor. Biraz sonra yeniden dene.'}};}
function logRequestFailure(error,request,stage='request'){
 const route=String(request.url??'').split('?')[0].slice(0,100);
 console.error(JSON.stringify({
  event:'request_failed',stage,method:request.method,route,
  code:String(error.code??'unknown').slice(0,50),
  ...(error.routine?{routine:String(error.routine).slice(0,100)}:{}),
  ...(error.schema?{schema:String(error.schema).slice(0,80)}:{}),
  ...(error.table?{table:String(error.table).slice(0,80)}:{}),
  ...(error.constraint?{constraint:String(error.constraint).slice(0,100)}:{}),
  ...(error.detail?{detail:String(error.detail).slice(0,240)}:{}),
  ...(error.hint?{hint:String(error.hint).slice(0,240)}:{}),
  message:String(error.message??'').slice(0,240),
 }));
}
async function bodyOf(request,maximum=65536,raw=false){
 let size=0;const chunks=[];
 for await(const chunk of request){size+=chunk.length;if(size>maximum)throw new ApiError(413,'resource-exhausted','İstek çok büyük.');chunks.push(chunk);}
 const text=Buffer.concat(chunks).toString('utf8');if(raw)return text;
 try{return JSON.parse(text);}catch{throw new ApiError(400,'invalid-argument','İstek okunamadı.');}
}
function rateLimit(uid,ip){
 const key=uid||ip;const now=Date.now();let item=buckets.get(key);
 if(!item||item.until<now){item={until:now+1000,n:0};buckets.set(key,item);}
 if(++item.n>120)throw new ApiError(429,'resource-exhausted','Çok hızlı işlem yapılıyor. Biraz bekle.');
 if(buckets.size>10000)for(const [k,v] of buckets)if(v.until<now)buckets.delete(k);
}
async function watch(body,auth,response,request){
 if(body.kind!=='document'&&body.kind!=='query')throw new ApiError(400,'invalid-argument','İzleme isteği geçersiz.');
 if(subscriptions.size>=300||[...subscriptions].filter(s=>s.uid===auth.uid).length>=40)throw new ApiError(429,'resource-exhausted','Çok fazla açık ekran var.');
 let last='',closed=false,running=false,dirty=false,flushTimer;
 const delta=body.delta===true?new WatchDelta():null;
 const initial=await read(body,auth);
 response.writeHead(200,{'content-type':'text/event-stream; charset=utf-8','cache-control':'no-store','x-accel-buffering':'no'});
 response.flushHeaders();
 const output=value=>{
  if(closed)return;
  if(delta){value=delta.next(value);if(value===null)return;}
  const data=JSON.stringify(value);
  if(data.length>64*1024*1024)throw new ApiError(413,'resource-exhausted','Bu liste çok büyük. Daha küçük bir bölüm aç.');
  const hash=createHash('sha256').update(data).digest('hex');
  if(hash!==last){if(response.writableLength>8*1024*1024)throw new ApiError(429,'resource-exhausted','Bağlantı yavaşladı.');response.write('data: '+data+'\n\n');last=hash;}
 };
 const tick=async()=>{
  if(closed)return;
  if(running){dirty=true;return;}running=true;
  // Engel, izleme kurulurken verilmis olabilir; her turda yeniden bakilir.
  try{
   if(auth.uid&&(await accountAccess(pool,auth.uid)).banned){response.end();return;}
   output(await read(body,auth));
  }catch(e){try{logRequestFailure(e,request,'watch_tick');}catch{}try{if(!closed){response.write('event: failure\ndata: '+JSON.stringify(errorBody(e))+'\n\n');response.end();}}catch{}}
  finally{running=false;if(dirty){dirty=false;queueMicrotask(()=>{tick().catch(()=>{});});}}
 };
 const sub={uid:auth.uid,end:()=>response.end(),notify:(changed)=>{
  if(!affectsWatch(body,changed))return;
  dirty=true;
  if(!flushTimer)flushTimer=setTimeout(()=>{flushTimer=null;if(!closed){dirty=false;tick().catch(()=>{});}},25);
 }};subscriptions.add(sub);
 const poll=setInterval(()=>{if(dirty){dirty=false;tick().catch(()=>{});}else if(!closed)response.write(': ping\n\n');},15000);
 const expiryPoll=setInterval(()=>{tick().catch(()=>{});},30000);
 const expires=setTimeout(()=>response.end(),Math.max(1,Math.min(auth.expires-Date.now(),30*60*1000)));
 const close=()=>{closed=true;clearTimeout(flushTimer);clearInterval(poll);clearInterval(expiryPoll);clearTimeout(expires);subscriptions.delete(sub);};
 response.once('close',close);response.once('error',close);
 try{output(initial);}catch{response.end();}
}
const adminRoot=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../../admin-panel');
const adminTypes={'.html':'text/html; charset=utf-8','.css':'text/css; charset=utf-8','.js':'text/javascript; charset=utf-8'};
function adminFile(pathname){
 const rel=pathname==='/admin'||pathname==='/admin/'?'index.html':pathname.slice('/admin/'.length);
 if(!rel||rel.includes('\0')||rel.split('/').some(part=>!part||part==='.'||part==='..'))throw new ApiError(404,'not-found','Bu adres bulunamadı.');
 const file=path.resolve(adminRoot,rel);
 if(file!==adminRoot&&!file.startsWith(adminRoot+path.sep))throw new ApiError(404,'not-found','Bu adres bulunamadı.');
 return file;
}
const newsFeed=createNewsFeed();
const server=http.createServer(async(request,response)=>{
 try{
  // nginx'in yazdığı X-Real-IP burada üretilir; istemcinin yolladığı değer ezilir. Bu başlık aynı
  // zamanda isteği "dışarıdan" sayar, yani panel parolasız yerel tünel muamelesi görmez.
  // shortcut: cf-connecting-ip Render'ın önündeki Cloudflare'a güvenir; başka barındırıcıda değiştir.
  if(listenHost!=='127.0.0.1')request.headers['x-real-ip']=String(request.headers['cf-connecting-ip']??request.socket.remoteAddress);
  if(request.url==='/health'&&request.method==='GET'){await ready();send(response,200,{ok:true,status:'ready',mode:primary?'primary':'migration-bridge'});return;}
  if(request.url==='/account/me'&&request.method==='GET'){
   const auth=await authenticateActive(request);
   rateLimit(auth.uid,request.socket.remoteAddress);
   send(response,200,await accountMe(pool,auth,process.env.NEURAL_ADMIN_UID));return;
  }
  if(request.url==='/account/ban'&&request.method==='GET'){
   const auth=await authenticateActive(request,{allowBanned:true});
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   send(response,200,await banRecord(pool,auth.uid));return;
  }
  if(request.url==='/storage/status'&&request.method==='GET'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Depolamayı görmek için giriş yap.');
   if(auth.uid!==process.env.NEURAL_ADMIN_UID)throw new ApiError(403,'permission-denied','Depolamayı yalnızca yönetici görebilir.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   const [storage,turn]=await Promise.all([storageStatus(pool),turnUsage(process.env)]);
   send(response,200,{...storage,turn});return;
  }
  if(request.url==='/turn'&&request.method==='GET'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   if(!await services.store.reserve('turn:'+auth.uid,30))throw new ApiError(429,'resource-exhausted','Çok fazla arama denemesi. 10 dakika sonra yeniden dene.');
   send(response,200,await turnServers(process.env));return;
  }
  if(request.url==='/v1/capabilities'&&request.method==='GET'){
   await ready();
   send(response,200,{protocol:2,primaryWrites:primary});return;
  }
  const configured=process.env.NEURAL_PUBLIC_URL||process.env.RENDER_EXTERNAL_URL;
  const proto=request.socket?.encrypted?'https':'http';
  const url=new URL(request.url,configured||`${proto}://${request.headers.host||'localhost'}`);
  if(url.pathname==='/admin'||url.pathname.startsWith('/admin/')){
   // Panel sayfalari herkese acik (veri icermez). API: SSH tuneliyle yerel baglanti
   // veya NEURAL_PANEL_PASS ile acilan imzali oturum cerezi gerekir.
   const proxied=Boolean(request.headers['x-real-ip']||request.headers['x-forwarded-proto']);
   const clientIp=String(request.headers['x-real-ip']||request.socket.remoteAddress||'unknown');
   if(request.method==='POST'&&url.pathname==='/admin/ticket'){
    const body=await bodyOf(request,1024);
    const session=await panelAuth.redeem(body?.ticket);
    await panelActor(pool,session.uid,process.env.NEURAL_ADMIN_UID);
    response.writeHead(200,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','set-cookie':sessionCookie(session.value)});
    response.end(JSON.stringify({ok:true}));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/code'){
    // Başka sitenin kendi koduyla tarayıcıya oturum açtırmasını özel başlık engeller.
    if(request.headers['x-neural-admin']!=='1')throw new ApiError(403,'permission-denied','Istek reddedildi.');
    const body=await bodyOf(request,1024);
    const session=await panelAuth.redeemCode(body?.code,clientIp);
    await panelActor(pool,session.uid,process.env.NEURAL_ADMIN_UID);
    response.writeHead(200,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','set-cookie':sessionCookie(session.value)});
    response.end(JSON.stringify({ok:true}));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/login'){
    // Parola hesaba bağlı değil: internetten kapalı, yalnızca SSH tüneliyle kurtarma yolu.
    if(proxied)throw new ApiError(403,'permission-denied','Panele uygulamadan alacağın giriş koduyla gir.');
    const body=await bodyOf(request,1024);
    const session=await panelAuth.login(body?.password,clientIp);
    response.writeHead(200,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','set-cookie':sessionCookie(session.value)});
    response.end(JSON.stringify({ok:true}));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/logout'){
    response.writeHead(200,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','set-cookie':clearedSessionCookie()});
    response.end(JSON.stringify({ok:true}));return;
   }
   let actor=null;
   if(url.pathname.startsWith('/admin/api/')){
    const session=await panelAuth.session(cookieValue(request.headers.cookie,ADMIN_COOKIE));
    if(proxied&&!session?.uid)throw new ApiError(401,'unauthenticated','Panele giris yap.');
    // Baska sitelerden gelen sahte istekleri engeller (ozel baslik CORS onayi ister).
    if(request.method!=='GET'&&request.headers['x-neural-admin']!=='1')throw new ApiError(403,'permission-denied','Istek reddedildi.');
    const uid=session?.uid??null;
    if(uid){
     const access=await accountAccess(pool,uid);
     if(access.banned||access.deleted)throw new ApiError(401,'unauthenticated','Bu hesap panele giremez.');
    }
    actor=await panelActor(pool,uid,process.env.NEURAL_ADMIN_UID);
    assertPanelRoute(actor,request.method,url.pathname.slice('/admin/api/'.length));
    // Yetkili; kendisine, asıl yöneticiye veya (cezada) başka yetkiliye dokunamaz, e-posta göremez.
    if(!actor.founder){
     const route=url.pathname.slice('/admin/api/'.length),founderUid=process.env.NEURAL_ADMIN_UID;
     const own=ids=>ids.some(id=>id===actor.uid||id===founderUid);
     const noEmail=data=>({rows:data.rows.map(({email,...row})=>row)});
     const visibleResets=async()=>(await listPasswordResetLogs(pool)).rows.filter(r=>r.uid!==founderUid);
     if(route==='bans'){send(response,200,noEmail(await listBans(pool)));return;}
     if(route==='logs'){send(response,200,noEmail(await listAccounts(pool)));return;}
     if(route==='password-reset-logs'){send(response,200,noEmail({rows:await visibleResets()}));return;}
     if(route==='reports'){
      const {rows}=await listReports(pool,url.searchParams.get('uid'));
      send(response,200,{rows:rows.filter(r=>!own([r.reporter.uid,...r.targets.map(t=>t.uid)]))});return;
     }
     if(request.method==='POST'){
      const body=await bodyOf(request,1024);
      if(route==='accounts/ban'||route==='accounts/unban'){
       // Uygulama içi kurallarla aynı denetim.
       const action=route.slice('accounts/'.length);
       if(body?.uid===actor.uid||body?.uid===founderUid)throw new ApiError(403,'permission-denied','Bu hesaba işlem yapamazsın.');
       if(action==='ban'){
        const other=await accountMe(pool,{uid:String(body?.uid)},founderUid);
        if(other.panel||other.perms.length)throw new ApiError(403,'permission-denied','Başka bir yetkiliye işlem yapamazsın.');
        const done=await banAccount(pool,getFirestore(),body?.uid,body?.reason,founderUid,{staff:actor.uid});
        dropSubscriptions(body.uid);send(response,200,done);return;
       }
       send(response,200,await unbanAccount(pool,getAuth(),getFirestore(),body?.uid,{founderUid}));return;
      }
      if(route==='reports/close'){
       const open=(await listReports(pool)).rows.find(r=>String(r.id)===String(body?.id));
       if(!open||own([open.reporter.uid,...open.targets.map(t=>t.uid)]))throw new ApiError(403,'permission-denied','Bu şikâyeti kapatamazsın.');
       send(response,200,await closeReport(pool,body.id));return;
      }
      if(!(await visibleResets()).some(r=>String(r.id)===String(body?.id)))throw new ApiError(404,'not-found','Bu istek bulunamadı.');
      if(route==='password-reset-reject'){send(response,200,await rejectPasswordReset(pool,body.id));return;}
      if(route==='password-reset-delete'){send(response,200,await deletePasswordReset(pool,body.id));return;}
      throw new ApiError(403,'permission-denied','Bu işlem için yetkin yok.');
     }
    }
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/session'){
    send(response,200,{ok:true,founder:actor.founder,perms:actor.perms});return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/password'){
    // Mevcut sifre dogrulanir; basarili olursa butun oturumlar kapanir ve
    // panel yeni sifreyle tekrar giris ister.
    const body=await bodyOf(request,1024);
    await panelAuth.change(body?.current,body?.next,clientIp);
    response.writeHead(200,{'content-type':'application/json; charset=utf-8','cache-control':'no-store','set-cookie':clearedSessionCookie()});
    response.end(JSON.stringify({changed:true}));return;
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/bans'){
    send(response,200,await listBans(pool));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/accounts/ban'){
    const body=await bodyOf(request,1024);
    const banned=await banAccount(pool,getFirestore(),body?.uid,body?.reason,process.env.NEURAL_ADMIN_UID);
    dropSubscriptions(body.uid);send(response,200,banned);return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/accounts/unban'){
    const body=await bodyOf(request,1024);
    send(response,200,await unbanAccount(pool,getAuth(),getFirestore(),body?.uid));return;
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/releases'){
    send(response,200,await listReleases(services.store));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/rollback'){
    const body=await bodyOf(request,1024);
    send(response,200,await activateRelease(services.store,body?.name));return;
   }
   if(url.pathname==='/admin/api/message'||url.pathname==='/admin/api/message/send'){
    // Kişi listesi ve gönderim, yerel tünelde de panel parolasıyla açılmış oturum ister.
    // Yetkili buraya gelemez (assertPanelRoute); burada yalnızca oturumun varlığı aranır.
    if(!await panelAuth.session(cookieValue(request.headers.cookie,ADMIN_COOKIE)))throw new ApiError(401,'unauthenticated','Panele giris yap.');
    const adminUid=process.env.NEURAL_ADMIN_UID;
    if(request.method==='GET'&&url.pathname==='/admin/api/message'){
     const [releases,recipients]=await Promise.all([releaseNotes(services.store),listRecipients(pool,adminUid)]);
     send(response,200,{releases,recipients});return;
    }
    if(request.method==='POST'&&url.pathname==='/admin/api/message/send'){
     await ready();
     send(response,200,await sendAdminMessage(await bodyOf(request,32768),{pool,services,authAdmin:getAuth(),adminUid,apiKey:process.env.FIREBASE_API_KEY}));return;
    }
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/logs'){
    send(response,200,await listAccounts(pool));return;
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/password-reset-logs'){
    send(response,200,await listPasswordResetLogs(pool));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/password-reset-approve'){
    const body=await bodyOf(request,1024);
    send(response,200,await completePasswordReset(pool,getAuth(),body?.id));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/password-reset-reject'){
    const body=await bodyOf(request,1024);
    send(response,200,await rejectPasswordReset(pool,body?.id));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/password-reset-delete'){
    const body=await bodyOf(request,1024);
    send(response,200,await deletePasswordReset(pool,body?.id));return;
   }
   if(request.method==='GET'&&url.pathname==='/admin/api/reports'){
    send(response,200,await listReports(pool,url.searchParams.get('uid')));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/reports/close'){
    const body=await bodyOf(request,1024);
    send(response,200,await closeReport(pool,body?.id));return;
   }
   if(request.method==='POST'&&url.pathname==='/admin/api/accounts/delete'){
    const body=await bodyOf(request,1024);
    if(body?.uid===process.env.NEURAL_ADMIN_UID)throw new ApiError(400,'invalid-argument','Yönetici hesabı bu panelden silinemez.');
    send(response,200,await purgeAccount(pool,getFirestore(),getAuth(),body?.uid));return;
   }
   if(request.method!=='GET')throw new ApiError(404,'not-found','Bu adres bulunamadı.');
   const file=adminFile(url.pathname);
   const body=readFileSync(file);
   response.writeHead(200,{'content-type':adminTypes[path.extname(file)]||'application/octet-stream','cache-control':'no-store','x-content-type-options':'nosniff'});
   response.end(body);return;
  }
  if(request.method==='GET'&&url.pathname==='/news'){
   // news.json'a elle eklenen haberler RSS'ten gelenlerin önünde kalır.
   const manual=JSON.parse(readFileSync(new URL('./pages/news.json',import.meta.url),'utf8'));
   const news=[...manual,...await newsFeed()];
   response.setHeader('cache-control','max-age=300');
   send(response,200,news);return;
  }
  if(request.method==='POST'&&url.pathname==='/account/panel-ticket'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   await panelActor(pool,auth.uid,process.env.NEURAL_ADMIN_UID);
   send(response,200,{ticket:panelAuth.issueTicket(auth.uid)});return;
  }
  if(request.method==='POST'&&url.pathname==='/account/panel-code'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   await panelActor(pool,auth.uid,process.env.NEURAL_ADMIN_UID);
   send(response,200,{code:panelAuth.issueCode(auth.uid)});return;
  }
  if(url.pathname.startsWith('/account/admin/')){
   const auth=await authenticateActive(request);
   const action=url.pathname.slice('/account/admin/'.length);
   const get=action==='users'||action==='reports'||action==='groups';
   if(request.method!==(get?'GET':'POST'))throw new ApiError(404,'not-found','Bu adres bulunamadı.');
   rateLimit(auth.uid,request.headers['x-real-ip']??request.socket.remoteAddress);
   const body=get?null:await bodyOf(request,2048);
   const result=await adminAction(action,{pool,authAdmin:getAuth(),firestore:getFirestore(),auth,adminUid:process.env.NEURAL_ADMIN_UID,body});
   if(action==='ban')dropSubscriptions(body.uid);
   if(action==='staff'&&!result.perms.includes('webPanel'))panelAuth.revoke(body.uid);
   send(response,200,result);return;
  }
  if(request.method==='POST'&&['/account/delete','/account/report'].includes(url.pathname)){
   const auth=await authenticateActive(request,{allowBanned:url.pathname==='/account/delete'});
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   const body=await bodyOf(request,2048);
   send(response,200,url.pathname==='/account/delete'
    ?await deleteOwnAccount(pool,getFirestore(),getAuth(),auth,process.env.NEURAL_ADMIN_UID)
    :await reportAbuse(pool,services.store,auth,body));return;
  }
  if(request.method==='POST'&&url.pathname==='/presence'){
   const auth=await authenticateActive(request);rateLimit(auth.uid,request.socket.remoteAddress);await ready();
   const body=await bodyOf(request,1024);
   send(response,200,await recordPresence(pool,auth,body));return;
  }
  if(request.method==='POST'&&url.pathname==='/v1/media/chunks'){
   const auth=await authenticateActive(request);rateLimit(auth.uid,request.socket.remoteAddress);await ready();
   const data=await mediaBinary(pool,auth,await bodyOf(request,32768));
   response.writeHead(200,{'content-type':'application/octet-stream','content-length':data.length,'cache-control':'no-store','x-content-type-options':'nosniff'});
   response.end(data);return;
  }
  if(request.method==='POST'&&url.pathname==='/internal/legacy-wake'){
   await ready();if(!primary)throw new ApiError(503,'unavailable','Geçiş henüz başlamadı.');
   const body=authenticateLegacyWake(request.headers,await bodyOf(request,4096,true));
   send(response,200,await services.nudge('/nudge',body,{uid:body.uid},{scheduled:true}));return;
  }
  if(request.method==='GET'&&['/updates/latest','/updates/apk'].includes(url.pathname)){
   const auth=await authenticateActive(request);rateLimit(auth.uid,request.socket.remoteAddress);
   await privateUpdate(services.store,auth,url,response);return;
  }
  if(request.method==='POST'&&url.pathname==='/account/password-reset-log'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   const body=await bodyOf(request,2048);
   const email=typeof body.email==='string'?body.email.slice(0,200):'';
   const status=body.status==='sent'?'sent':'error';
   const detail=typeof body.detail==='string'?body.detail.slice(0,500):'';
   await pool.query(`CREATE TABLE IF NOT EXISTS neural.password_reset_logs(
     id bigserial PRIMARY KEY,
     email text NOT NULL,
     requested_at timestamptz NOT NULL DEFAULT now(),
     status text NOT NULL,
     detail text NOT NULL DEFAULT ''
   )`);
   await pool.query('INSERT INTO neural.password_reset_logs(email,status,detail) VALUES($1,$2,$3)',[email,status,detail]);
   send(response,200,{ok:true});return;
  }
  if(request.method==='POST'&&url.pathname==='/account/password-reset-request'){
   const body=await bodyOf(request,1024);
   // nginx arkasında soket adresi herkes için 127.0.0.1'dir.
   const ip=request.headers['x-real-ip']??request.socket.remoteAddress??'unknown';
   rateLimit(ip,ip);
   send(response,200,await requestPasswordReset(pool,services.store,body?.login,ip));return;
  }
  if(request.method==='POST'&&url.pathname==='/account/password-reset-complete'){
   const auth=await authenticateActive(request,{allowReset:true});
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   const body=await bodyOf(request,2048);
   send(response,200,await finishPasswordReset(getAuth(),auth,body?.password));return;
  }
  if(request.method==='POST'&&['/call','/account/resolve','/nudge','/nudge/schedule','/nudge/cancel','/heart'].includes(url.pathname)){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Yeniden giriş yap.');
   await ready();
   if(!primary)throw new ApiError(503,'unavailable','Sunucu geçişi hazırlanıyor.');
   const ip=request.headers['x-real-ip']??request.socket.remoteAddress;
   rateLimit(auth.uid,ip);
   const body=await bodyOf(request,4096);
   const result=url.pathname==='/call'?await services.call(body,auth):url.pathname==='/account/resolve'?await services.account(body,auth,ip):url.pathname==='/heart'?await services.heart(body,auth):await services.nudge(url.pathname,body,auth);
   send(response,200,result);return;
  }
  if(request.url==='/v1/commit'&&request.method==='POST'){
   const auth=await authenticateActive(request);
   if(!auth.uid)throw new ApiError(401,'unauthenticated','Oturumunu yeniden aç.');
   rateLimit(auth.uid,request.socket.remoteAddress);
   const body=await bodyOf(request,8*1024*1024);
   await assertGroupsOpen(pool,body);
   const result=await commit(pool,body,auth);
   void services.notifyChatMessages(result.createdMessages,auth,result.requestId).catch(error=>{
    console.error(JSON.stringify({event:'chat_notification_failed',code:String(error.code??'unknown').slice(0,50)}));
   });
   const {answered,...reply}=result;
   void services.notifyAnswers(answered,auth).catch(error=>{
    console.error(JSON.stringify({event:'question_notification_failed',code:String(error.code??'unknown').slice(0,50)}));
   });
   send(response,200,reply);return;
  }
  if(!['/v1/read','/v1/watch'].includes(request.url)||request.method!=='POST'){send(response,404,{error:{code:'not-found',message:'Bu adres bulunamadı.'}});return;}
  const auth=await authenticateActive(request);rateLimit(auth.uid,request.socket.remoteAddress);
  const body=await bodyOf(request);
  if(!['document','documents','query','count'].includes(body.kind))throw new ApiError(400,'invalid-argument','İşlem türü geçersiz.');
  if(request.url==='/v1/watch'){await watch(body,auth,response,request);return;}
  send(response,200,await read(body,auth));
 }catch(e){
  if(!response.headersSent)send(response,e instanceof ApiError?e.status:503,errorBody(e));else response.end();
  if(!(e instanceof ApiError))logRequestFailure(e,request);
 }
});
server.headersTimeout=15000;server.requestTimeout=120000;
server.listen(Number(process.env.PORT)||8080,listenHost,()=>console.log('{"event":"api_started"}'));
const listener=await pool.connect();
await listener.query('LISTEN neural_changes');
listener.on('notification',message=>{for(const s of subscriptions)s.notify(message.payload);});
listener.on('error',()=>{console.error('{"event":"database_listener_failed"}');process.exit(1);});
async function shutdown(){server.close();listener.release();await pool.end();process.exit(0);}
process.on('SIGTERM',shutdown);process.on('SIGINT',shutdown);
