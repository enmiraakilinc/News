// Eski hatırlatma isteğini VPS adresine iletir.
// A signed VPS request can use FCM transport without receiving Google credentials.
export async function internalPush(request,env,{fetch:fetcher=fetch,token}){
 const reject=(status,code)=>Response.json({error:{code}},{status,headers:{'cache-control':'no-store'}});
 if(request.method!=='POST')return reject(405,'method_not_allowed');
 if(!env.NEURAL_PUSH_SECRET||!env.FIREBASE_PROJECT_ID){
  console.error(JSON.stringify({event:'internal_push_configuration_missing',pushSecret:!!env.NEURAL_PUSH_SECRET,projectId:!!env.FIREBASE_PROJECT_ID}));
  return reject(503,'push_configuration_missing');
 }
 const time=request.headers.get('x-neural-time')??'',signature=request.headers.get('x-neural-signature')??'';
 if(!/^\d{13}$/.test(time)||Math.abs(Date.now()-Number(time))>60000||!/^[a-f0-9]{64}$/.test(signature))return reject(401);
 const raw=await request.text();if(raw.length>16384)return reject(413);
 const key=await crypto.subtle.importKey('raw',new TextEncoder().encode(env.NEURAL_PUSH_SECRET),{name:'HMAC',hash:'SHA-256'},false,['verify']);
 const bytes=Uint8Array.from(signature.match(/../g),v=>parseInt(v,16));
 if(!await crypto.subtle.verify('HMAC',key,bytes,new TextEncoder().encode(time+'\n'+raw)))return reject(401);
 let body;try{body=JSON.parse(raw);}catch{return reject(400);}
 const message=body.message;
 if(!/^[a-f0-9-]{36}$/.test(body.id??'')||typeof message?.token!=='string'||message.token.length<20||message.token.length>4096
  ||!['wake','voice_call','voice_call_end','chat','heart','turn'].includes(message.data?.type)
  ||Object.values(message.data).some(v=>typeof v!=='string'||v.length>1024)||Object.keys(message.data).length>12
  ||Object.keys(message).some(k=>!['token','data','android'].includes(k))
  ||message.android?.priority!=='HIGH'||!['45s','60s','3600s'].includes(message.android?.ttl)
  ||Object.keys(message.android??{}).some(k=>!['priority','ttl','collapse_key'].includes(k)))return reject(400);
 let access;
 try{
  access=await token();
  if(typeof access!=='string'||!access)throw Error('empty_access_token');
 }catch(error){
  console.error(JSON.stringify({event:'internal_push_oauth_failed',error:String(error?.name??'Error').slice(0,40)}));
  return reject(503,'fcm_auth_token_unavailable');
 }
 let guardResponse;
 try{
  const guard=env.WAKE_RATE.get(env.WAKE_RATE.idFromName('vps-push:'+body.id));
  guardResponse=await guard.fetch(new Request('https://internal/account/reserve',{method:'POST',body:JSON.stringify({limit:1})}));
 }catch(error){
  console.error(JSON.stringify({event:'internal_push_rate_limit_failed',error:String(error?.name??'Error').slice(0,40)}));
  return reject(503,'push_rate_limit_unavailable');
 }
 if(!guardResponse.ok)return reject(409,'push_request_replayed');
 let response;
 try{
  response=await fetcher('https://fcm.googleapis.com/v1/projects/'+env.FIREBASE_PROJECT_ID+'/messages:send',{
   method:'POST',headers:{Authorization:'Bearer '+access,'content-type':'application/json'},body:JSON.stringify({message})
  });
 }catch(error){
  console.error(JSON.stringify({event:'internal_push_fcm_network_failed',error:String(error?.name??'Error').slice(0,40)}));
  return reject(503,'fcm_network_unavailable');
 }
 if(response.ok)return Response.json({accepted:true},{status:200,headers:{'cache-control':'no-store'}});
 let result={};try{result=await response.json();}catch{}
 const fcmStatus=result?.error?.status??'UNKNOWN';
 const details=Array.isArray(result?.error?.details)?result.error.details:[];
 const fcmCode=details.find(item=>item?.['@type']==='type.googleapis.com/google.firebase.fcm.v1.FcmError')?.errorCode;
 console.error(JSON.stringify({event:'internal_push_fcm_rejected',httpStatus:response.status,fcmStatus:String(fcmStatus).slice(0,40),fcmCode:String(fcmCode??'').slice(0,40)}));
 if(fcmCode==='UNREGISTERED')return reject(410,'fcm_device_unregistered');
 if(fcmCode==='INVALID_ARGUMENT'||fcmStatus==='INVALID_ARGUMENT')return reject(400,'fcm_invalid_argument');
 if(response.status===401||response.status===403)return reject(503,'fcm_service_account_rejected');
 if(response.status===429||response.status>=500)return reject(503,'fcm_temporarily_unavailable');
 return reject(502,'fcm_request_rejected');
}
