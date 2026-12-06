// Web yonetim paneli oturumu: NEURAL_PANEL_PASS ile giris, imzali kisa omurlu cerez.
import {createHash,createHmac,timingSafeEqual} from 'node:crypto';
import {ApiError} from './access.mjs';

export const ADMIN_COOKIE='neural_admin';
const LIFETIME_MS=12*60*60*1000;
const MAX_FAILURES=5,FAILURE_WINDOW_MS=15*60*1000;
const failures=new Map();

const digest=value=>createHash('sha256').update(String(value)).digest();
const keyOf=secret=>createHmac('sha256',digest(secret)).update('neural-admin-session-v1').digest();
const sign=(secret,expires)=>createHmac('sha256',keyOf(secret)).update(String(expires)).digest('base64url');

/** Sifre dogruysa imzali cerez degeri dondurur; yanlis denemeler IP basina sinirlanir. */
export function adminLogin(secret,password,ip,now=Date.now()){
 if(typeof secret!=='string'||secret.length<8)
  throw new ApiError(503,'unavailable','Panel sifresi sunucuda ayarlanmamis (NEURAL_PANEL_PASS).');
 const key=String(ip||'unknown');
 const item=failures.get(key);
 if(item&&item.until>now&&item.n>=MAX_FAILURES)
  throw new ApiError(429,'resource-exhausted','Cok fazla hatali deneme. 15 dakika sonra yeniden dene.');
 const ok=typeof password==='string'&&password.length<=200&&timingSafeEqual(digest(password),digest(secret));
 if(!ok){
  const next=item&&item.until>now?item:{n:0,until:now+FAILURE_WINDOW_MS};
  next.n++;failures.set(key,next);
  if(failures.size>5000)for(const [k,v] of failures)if(v.until<now)failures.delete(k);
  throw new ApiError(401,'unauthenticated','Panel sifresi yanlis.');
 }
 failures.delete(key);
 const expires=now+LIFETIME_MS;
 return {value:expires+'.'+sign(secret,expires),maxAge:Math.floor(LIFETIME_MS/1000)};
}

export function cookieValue(header,name=ADMIN_COOKIE){
 for(const part of String(header||'').split(';')){
  const index=part.indexOf('=');
  if(index>0&&part.slice(0,index).trim()===name)return part.slice(index+1).trim();
 }
 return null;
}

/** Cerez gecerli ve suresi dolmamis mi? */
export function adminSessionValid(secret,cookie,now=Date.now()){
 if(typeof secret!=='string'||secret.length<8||typeof cookie!=='string')return false;
 const [expiresText,signature]=cookie.split('.');
 const expires=Number(expiresText);
 if(!Number.isSafeInteger(expires)||expires<=now||expires>now+LIFETIME_MS||!signature)return false;
 const expected=Buffer.from(sign(secret,expires));
 const given=Buffer.from(signature);
 return given.length===expected.length&&timingSafeEqual(given,expected);
}

export function sessionCookie(value,maxAge){
 return `${ADMIN_COOKIE}=${value}; Path=/admin; Max-Age=${maxAge}; HttpOnly; Secure; SameSite=Strict`;
}

export function resetAdminFailuresForTest(){failures.clear();}
