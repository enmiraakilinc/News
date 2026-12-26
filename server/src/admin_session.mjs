// Web yonetim paneli oturumu ve sifresi.
// - Ilk sifre sunucudaki NEURAL_PANEL_PASS degeridir. Panelden sifre degistirilince
//   yeni sifrenin scrypt ozeti neural.admin_panel_auth tablosuna yazilir ve o andan
//   itibaren giris yalnizca yeni sifreyle olur (NEURAL_PANEL_PASS artik giris icin
//   kabul edilmez, yalnizca cerez imzasinin gizli parcasi olarak kalir).
// - Oturum cerezi tarayici oturumu cerezidir (Max-Age yok) ve en fazla 2 saat gecerlidir.
// - Cerez imzasi gecerli sifre ozetine baglidir: sifre degisince eski butun oturumlar
//   (degistiren dahil) gecersiz olur ve yeni sifreyle tekrar giris istenir.
import {createHash,createHmac,randomBytes,randomInt,scrypt,timingSafeEqual} from 'node:crypto';
import {ApiError} from './access.mjs';

export const ADMIN_COOKIE='neural_admin';
export const SESSION_LIFETIME_MS=2*60*60*1000;
export const MIN_PANEL_PASSWORD=10;
const MAX_PANEL_PASSWORD=200;
const MAX_FAILURES=5,FAILURE_WINDOW_MS=15*60*1000;
const failures=new Map();
export const TICKET_LIFETIME_MS=60*1000;
export const CODE_LIFETIME_MS=3*60*1000;
export const CODE_MAX_MISSES=20;
// Elle yazılacağı için karışan 0/O ve 1/I/L yok. 31^12, yaklaşık 59 bit.
const CODE_ALPHABET='23456789ABCDEFGHJKMNPQRSTUVWXYZ';
const CODE_LENGTH=12;

const digest=value=>createHash('sha256').update(String(value)).digest();
const scryptHex=(password,salt)=>new Promise((resolve,reject)=>
 scrypt(String(password),Buffer.from(salt,'hex'),32,{N:16384,r:8,p:1},(error,key)=>error?reject(error):resolve(key.toString('hex'))));

function checkThrottle(ip,now){
 const item=failures.get(String(ip||'unknown'));
 if(item&&item.until>now&&item.n>=MAX_FAILURES)
  throw new ApiError(429,'resource-exhausted','Cok fazla hatali deneme. 15 dakika sonra yeniden dene.');
}
function recordFailure(ip,now){
 const key=String(ip||'unknown');
 const item=failures.get(key);
 const next=item&&item.until>now?item:{n:0,until:now+FAILURE_WINDOW_MS};
 next.n++;failures.set(key,next);
 if(failures.size>5000)for(const [k,v] of failures)if(v.until<now)failures.delete(k);
}

export class AdminPanelAuth {
 constructor(pool,envSecret,{now=()=>Date.now()}={}){
  this.pool=pool;this.envSecret=envSecret;this.now=now;
  this.stored=undefined;this.loading=null;
  this.tickets=new Map();
  this.codes=new Map();
  this.revoked=new Map();
 }

 /** Bilgisayardan giriş kodu: tek kullanımlık, hesap başına tek açık kod. Yalnızca özeti bellekte durur. */
 issueCode(uid){
  this.requireConfigured();
  const now=this.now();
  for(const [key,item] of this.codes)if(item.expires<=now||item.uid===uid)this.codes.delete(key);
  const code=Array.from({length:CODE_LENGTH},()=>CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('');
  this.codes.set(digest(code).toString('hex'),{uid,expires:now+CODE_LIFETIME_MS,misses:0});
  return code.match(/.{4}/g).join('-');
 }

 /** Kodu harcar. Yanlış denemeler IP başına sınırlanır; her yanlış deneme açık kodların hakkından da düşer. */
 async redeemCode(code,ip){
  this.requireConfigured();
  await this.load();
  const now=this.now(),source='code:'+(ip||'unknown');
  checkThrottle(source,now);
  const plain=typeof code==='string'&&code.length<=40?code.replace(/[\s-]/g,'').toUpperCase():'';
  const key=digest(plain).toString('hex');
  const item=this.codes.get(key);
  this.codes.delete(key);
  if(!item||item.expires<=now){
   recordFailure(source,now);
   for(const [k,v] of this.codes)if(++v.misses>=CODE_MAX_MISSES)this.codes.delete(k);
   throw new ApiError(401,'unauthenticated','Kod geçersiz veya süresi dolmuş. Uygulamadan yeni kod al.');
  }
  failures.delete(source);
  return this.accountSession(item.uid,now);
 }

 /** Panel yetkisi geri alınınca o hesabın oturumu, bileti ve kodu düşer. */
 revoke(uid){
  for(const map of [this.tickets,this.codes])for(const [key,item] of map)if(item.uid===uid)map.delete(key);
  this.revoked.set(uid,this.now());
 }

 accountSession(uid,now){
  const expires=now+SESSION_LIFETIME_MS;
  return {uid,value:`${uid}.${expires}.${this.sign(`u\n${uid}\n${expires}`)}`};
 }

 /** Uygulamada oturumu doğrulanan hesap için tek kullanımlık, kısa ömürlü panel giriş bileti. */
 issueTicket(uid){
  this.requireConfigured();
  const now=this.now();
  // Hesap başına tek açık bilet.
  for(const [key,item] of this.tickets)if(item.expires<=now||item.uid===uid)this.tickets.delete(key);
  const ticket=randomBytes(32).toString('base64url');
  this.tickets.set(digest(ticket).toString('hex'),{uid,expires:now+TICKET_LIFETIME_MS});
  return ticket;
 }

 /** Bileti harcar ve hesaba bağlı oturum çerezi döndürür. */
 async redeem(ticket){
  this.requireConfigured();
  await this.load();
  const key=digest(typeof ticket==='string'?ticket:'').toString('hex');
  const item=this.tickets.get(key);
  this.tickets.delete(key);
  const now=this.now();
  if(!item||item.expires<=now)
   throw new ApiError(401,'unauthenticated','Giriş bağlantısı geçersiz veya süresi dolmuş. Uygulamadan yeniden aç.');
  return this.accountSession(item.uid,now);
 }

 /** {uid} döndürür (parola oturumunda uid null); geçersiz çerezde null. */
 async session(cookie){
  const parts=typeof cookie==='string'?cookie.split('.'):[];
  if(parts.length!==3)return await this.valid(cookie)?{uid:null}:null;
  if(typeof this.envSecret!=='string'||this.envSecret.length<8)return null;
  await this.load();
  const [uid,expiresText,signature]=parts,expires=Number(expiresText),now=this.now();
  if(!uid||!Number.isSafeInteger(expires)||expires<=now||expires>now+SESSION_LIFETIME_MS)return null;
  if(expires-SESSION_LIFETIME_MS<=this.revoked.get(uid))return null;
  const expected=Buffer.from(this.sign(`u\n${uid}\n${expires}`)),given=Buffer.from(signature);
  return given.length===expected.length&&timingSafeEqual(given,expected)?{uid}:null;
 }

 async load(){
  if(this.stored!==undefined)return;
  this.loading??=(async()=>{
   await this.pool.query(`CREATE TABLE IF NOT EXISTS neural.admin_panel_auth(
    id smallint PRIMARY KEY CHECK(id=1),salt text NOT NULL,hash text NOT NULL,
    changed_at timestamptz NOT NULL DEFAULT now())`);
   const result=await this.pool.query('SELECT salt,hash FROM neural.admin_panel_auth WHERE id=1');
   this.stored=result.rows[0]?{salt:result.rows[0].salt,hash:result.rows[0].hash}:null;
  })().finally(()=>{this.loading=null;});
  await this.loading;
 }

 requireConfigured(){
  if(typeof this.envSecret!=='string'||this.envSecret.length<8)
   throw new ApiError(503,'unavailable','Panel sifresi sunucuda ayarlanmamis (NEURAL_PANEL_PASS).');
 }

 signingKey(){
  return createHmac('sha256',digest(this.envSecret))
   .update('neural-admin-session-v2\n'+(this.stored?this.stored.hash:'env')).digest();
 }

 sign(expires){return createHmac('sha256',this.signingKey()).update(String(expires)).digest('base64url');}

 async matches(password){
  if(typeof password!=='string'||!password||password.length>MAX_PANEL_PASSWORD)return false;
  if(this.stored){
   const given=Buffer.from(await scryptHex(password,this.stored.salt),'hex');
   const expected=Buffer.from(this.stored.hash,'hex');
   return given.length===expected.length&&timingSafeEqual(given,expected);
  }
  return timingSafeEqual(digest(password),digest(this.envSecret));
 }

 /** Sifre dogruysa imzali oturum cerezi degeri dondurur; yanlis denemeler IP basina sinirlanir. */
 async login(password,ip){
  this.requireConfigured();
  await this.load();
  const now=this.now();
  checkThrottle(ip,now);
  if(!await this.matches(password)){
   recordFailure(ip,now);
   throw new ApiError(401,'unauthenticated','Panel sifresi yanlis.');
  }
  failures.delete(String(ip||'unknown'));
  const expires=now+SESSION_LIFETIME_MS;
  return {value:expires+'.'+this.sign(expires)};
 }

 /** Mevcut sifre dogrulanir, yeni sifre kaydedilir; butun acik oturumlar kapanir. */
 async change(current,next,ip){
  this.requireConfigured();
  await this.load();
  const now=this.now();
  checkThrottle(ip,now);
  if(!await this.matches(current)){
   recordFailure(ip,now);
   throw new ApiError(401,'permission-denied','Mevcut sifre yanlis.');
  }
  if(typeof next!=='string'||next.length<MIN_PANEL_PASSWORD||next.length>MAX_PANEL_PASSWORD)
   throw new ApiError(400,'invalid-argument',`Yeni sifre en az ${MIN_PANEL_PASSWORD}, en fazla ${MAX_PANEL_PASSWORD} karakter olmali.`);
  if(next.trim()!==next)throw new ApiError(400,'invalid-argument','Yeni sifre bosluk ile baslayamaz veya bitemez.');
  if(next===current)throw new ApiError(400,'invalid-argument','Yeni sifre mevcut sifreyle ayni olamaz.');
  const salt=randomBytes(16).toString('hex');
  const hash=await scryptHex(next,salt);
  await this.pool.query(`INSERT INTO neural.admin_panel_auth(id,salt,hash,changed_at) VALUES(1,$1,$2,now())
   ON CONFLICT(id) DO UPDATE SET salt=EXCLUDED.salt,hash=EXCLUDED.hash,changed_at=now()`,[salt,hash]);
  this.stored={salt,hash};
  failures.delete(String(ip||'unknown'));
  return {changed:true};
 }

 /** Cerez gecerli, suresi dolmamis ve gecerli sifreyle imzalanmis mi? */
 async valid(cookie){
  if(typeof this.envSecret!=='string'||this.envSecret.length<8||typeof cookie!=='string')return false;
  await this.load();
  const now=this.now();
  const [expiresText,signature]=cookie.split('.');
  const expires=Number(expiresText);
  if(!Number.isSafeInteger(expires)||expires<=now||expires>now+SESSION_LIFETIME_MS||!signature)return false;
  const expected=Buffer.from(this.sign(expires));
  const given=Buffer.from(signature);
  return given.length===expected.length&&timingSafeEqual(given,expected);
 }
}

export function cookieValue(header,name=ADMIN_COOKIE){
 for(const part of String(header||'').split(';')){
  const index=part.indexOf('=');
  if(index>0&&part.slice(0,index).trim()===name)return part.slice(index+1).trim();
 }
 return null;
}

/** Tarayici oturumu cerezi: Max-Age yok, tarayici kapaninca silinir. */
export function sessionCookie(value){
 return `${ADMIN_COOKIE}=${value}; Path=/admin; HttpOnly; Secure; SameSite=Strict`;
}
export function clearedSessionCookie(){
 return `${ADMIN_COOKIE}=; Path=/admin; Max-Age=0; HttpOnly; Secure; SameSite=Strict`;
}

export function resetAdminFailuresForTest(){failures.clear();}
