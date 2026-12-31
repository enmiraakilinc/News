// Uzak PostgreSQL (Aiven) için sertifika ayarı. NEURAL_DB_CA yoksa (Oracle) hiçbir şey değişmez.
// Panoya tek satır yapıştırılan sertifikadaki "\n" yazıları gerçek satır sonuna çevrilir.
export function dbSsl(env=process.env){
 return env.NEURAL_DB_CA?{ca:env.NEURAL_DB_CA.replace(/\\n/g,'\n')}:undefined;
}
