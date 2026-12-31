// BOŞ bir veritabanına şemayı bir kez kurar (Aiven). Süper kullanıcı gerekmez.
// Bağlantı ortam değişkenlerinden okunur: PGHOST PGPORT PGDATABASE PGUSER PGPASSWORD
// NEURAL_DB_CA NEURAL_API_DB_PASSWORD
import {readdirSync,readFileSync} from 'node:fs';
import pg from 'pg';
import {dbSsl} from './src/db_ssl.mjs';

const missing=['PGHOST','PGPORT','PGDATABASE','PGUSER','PGPASSWORD','NEURAL_DB_CA','NEURAL_API_DB_PASSWORD'].filter(name=>!process.env[name]);
if(missing.length)throw Error('Eksik ortam değişkeni: '+missing.join(', '));
const apiPassword=process.env.NEURAL_API_DB_PASSWORD;
if(apiPassword.length<16)throw Error('NEURAL_API_DB_PASSWORD en az 16 karakter olmalı.');

const sqlDir=new URL('./sql/',import.meta.url);
const admin=new pg.Client({ssl:dbSsl()});
await admin.connect();
try{
 // Hepsi tek işlemde: bir dosya hata verirse veritabanı boş kalır.
 await admin.query('BEGIN');
 const existing=await admin.query("SELECT to_regnamespace('neural') IS NOT NULL AS found");
 if(existing.rows[0].found)throw Error('neural şeması zaten var; bu betik yalnızca boş veritabanı içindir.');
 for(const file of readdirSync(sqlDir).filter(name=>/^\d{3}_.*\.sql$/.test(name)).sort()){
  // Dosyanın kendi BEGIN/COMMIT'i dıştaki işlemi erken bitirmesin.
  const sql=readFileSync(new URL(file,sqlDir),'utf8').replace(/^(BEGIN|COMMIT);\s*$/gm,'');
  try{await admin.query(sql);}catch(error){throw Error(file+': '+error.message);}
  console.log('tamam '+file);
 }
 // Taşınacak Firestore verisi yok, eşitleme servisi de çalışmıyor: sunucu doğrudan birincil.
 await admin.query("UPDATE neural.settings SET value='true' WHERE key='primary_writes'");
 await admin.query('ALTER ROLE neural_api PASSWORD '+admin.escapeLiteral(apiPassword));
 await admin.query('COMMIT');
}catch(error){
 await admin.query('ROLLBACK');
 throw error;
}finally{await admin.end();}

// Sunucunun kullanacağı rolle giriş denemesi.
const api=new pg.Client({ssl:dbSsl(),user:'neural_api',password:apiPassword});
await api.connect();
try{
 const mode=await api.query("SELECT value FROM neural.settings WHERE key='primary_writes'");
 if(mode.rows[0]?.value!==true)throw Error('primary_writes açılmamış.');
 console.log('Kurulum bitti; neural_api ile giriş yapılabiliyor.');
}finally{await api.end();}
