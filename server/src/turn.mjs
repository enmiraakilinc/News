// Aramalar için Cloudflare'dan kısa süreli TURN şifresi alır. Asıl anahtar sunucudan çıkmaz.
export async function turnServers(env,fetcher=fetch){
 const {TURN_KEY_ID:id,TURN_KEY_API_TOKEN:token}=env;
 const none={iceServers:[]};
 if(!id||!token)return none;
 try {
  const response=await fetcher(`https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(id)}/credentials/generate-ice-servers`,{
   method:'POST',headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},
   body:JSON.stringify({ttl:14400}),signal:AbortSignal.timeout(3000)});
  if(!response.ok)throw new Error('status '+response.status);
  const {iceServers}=await response.json();
  return {iceServers:Array.isArray(iceServers)?iceServers:[]};
 } catch (error) {
  // Aktarım alınamazsa arama doğrudan bağlantıyla denenir.
  console.error(JSON.stringify({event:'turn_failed',message:String(error.message).slice(0,80)}));
  return none;
 }
}

// Bu ay Cloudflare'dan telefonlara aktarılan veri. Ücretsiz sınır ayda 1.000 GB.
const TURN_FREE_BYTES=1e12;
export async function turnUsage(env,fetcher=fetch,now=new Date()){
 const {CLOUDFLARE_ACCOUNT_ID:account,CLOUDFLARE_ANALYTICS_TOKEN:token}=env;
 if(!/^[a-f0-9]{32}$/.test(account??'')||!token)return null;
 const today=now.toISOString().slice(0,10);
 const query=`{viewer{accounts(filter:{accountTag:"${account}"}){callsTurnUsageAdaptiveGroups(limit:1,filter:{date_geq:"${today.slice(0,8)}01",date_leq:"${today}"}){sum{egressBytes}}}}}`;
 try {
  const response=await fetcher('https://api.cloudflare.com/client/v4/graphql',{
   method:'POST',headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},
   body:JSON.stringify({query}),signal:AbortSignal.timeout(3000)});
  const groups=(await response.json()).data?.viewer?.accounts?.[0]?.callsTurnUsageAdaptiveGroups;
  if(!response.ok||!Array.isArray(groups))throw new Error('status '+response.status);
  const bytes=groups[0]?.sum?.egressBytes??0;
  return {bytes,limitBytes:TURN_FREE_BYTES,warning:bytes>=TURN_FREE_BYTES*0.8};
 } catch (error) {
  console.error(JSON.stringify({event:'turn_usage_failed',message:String(error.message).slice(0,80)}));
  return null;
 }
}
