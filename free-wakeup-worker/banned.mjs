// Engelli hesabin oturumu acik kalir; Oracle'a ugramayan yollar isarete buradan bakar.
// Isaret okunamazsa istek reddedilir.
export async function isBanned(fetcher,env,token,uid){
 const response=await fetcher(`https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents/bannedAccounts/${encodeURIComponent(uid)}`,{headers:{Authorization:`Bearer ${token}`}});
 if(response.status===404)return false;
 if(!response.ok)throw Error('ban');
 // until yoksa kalıcı ban.
 const until=(await response.json()).fields?.until?.timestampValue;
 return !until||Date.parse(until)>Date.now();
}
