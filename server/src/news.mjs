// Sabit RSS kaynaklarından haber toplar; yalnızca başlık, kısa özet, görsel ve bağlantı tutar.
import {createHash} from 'node:crypto';

export const SOURCES=[
 {name:'Evrim Ağacı',category:'Bilim',host:'evrimagaci.org',url:'https://evrimagaci.org/rss.xml'},
 {name:'Arkeofili',category:'Keşif',host:'arkeofili.com',url:'https://arkeofili.com/feed/'},
 {name:'Webtekno',category:'Yazılım',softwareOnly:true,host:'webtekno.com',url:'https://www.webtekno.com/rss.xml'},
 {name:'ShiftDelete.Net',category:'Yazılım',softwareOnly:true,host:'shiftdelete.net',url:'https://shiftdelete.net/feed'},
 {name:'DonanımHaber',category:'Yazılım',softwareOnly:true,host:'donanimhaber.com',url:'https://www.donanimhaber.com/rss/tum/'},
 {name:'CHIP',category:'Yazılım',softwareOnly:true,host:'chip.com.tr',url:'https://www.chip.com.tr/rss'},
 {name:'Hardware Plus',category:'Yazılım',softwareOnly:true,host:'hwp.com.tr',url:'https://hwp.com.tr/feed'},
];
const MAX_BYTES=2*1024*1024,TTL=30*60*1000,PER_SOURCE=20,SUMMARY=300;
const ENTITIES={amp:'&',lt:'<',gt:'>',quot:'"',apos:"'",nbsp:' ',hellip:'…',rsquo:'’',lsquo:'‘',rdquo:'”',ldquo:'“',ndash:'–',mdash:'—'};

const decode=text=>text.replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|[a-z]{2,8});/gi,(all,code)=>{
 if(code[0]!=='#')return ENTITIES[code]??all;
 const n=code[1].toLowerCase()==='x'?parseInt(code.slice(2),16):Number(code.slice(1));
 return n<=0x10ffff?String.fromCodePoint(n):all;
});
// İçerik güvenilmez: kapanmayan etiketlerde kare süreye düşmemek için regex yerine indexOf.
function tag(item,name){
 const open=item.indexOf('<'+name+'>');
 if(open<0)return '';
 const start=open+name.length+2,end=item.indexOf('</'+name+'>',start);
 if(end<0)return '';
 const value=item.slice(start,Math.min(end,start+20000)).trim();
 return value.startsWith('<![CDATA[')?value.slice(9,value.endsWith(']]>')?-3:undefined):decode(value);
}
const plain=html=>decode(html.replace(/<[^<>]*>/g,' ')).replace(/[<>\u0000-\u001f\u007f]/g,' ').replace(/\s+/g,' ').trim();
function https(value,host){
 try{
  const url=new URL(decode(value));
  if(url.protocol!=='https:'||url.username||url.password||url.href.length>1000)return null;
  if(host&&url.hostname!==host&&!url.hostname.endsWith('.'+host))return null;
  return url.href;
 }catch{return null;}
}
function summary(html){
 let text=plain(html).split('Devamı burada')[0].replace(/\[\d+\]/g,'').trim();
 if(text.length>SUMMARY)text=text.slice(0,SUMMARY).replace(/\s+\S*$/,'')+'…';
 return text;
}
// Genel teknoloji sitelerinden yalnızca yazılım haberleri alınır (araba, donanım elenir).
const SOFTWARE=/(?<!\p{L})(yazılım|uygulama|yapay zek|siber|güncelleme|windows|linux|android \d|ios(?!\p{L})|ios \d|chrome|tarayıcı|programlama|kodlama|geliştirici|açık kaynak|güvenlik açığı|veri ihlali|openai|chatgpt|gemini|claude|github|whatsapp|instagram|youtube)/u;
function categoryOf(text,fallback){
 const low=text.toLocaleLowerCase('tr-TR');
 if(/(?<!\p{L})(uzay|nasa|spacex|gezegen|teleskop|roket|astronot|mars(?!\p{L})|jüpiter|satürn|galaksi|gökada|kara delik|asteroit|güneş sistemi)/u.test(low))return 'Uzay';
 if(/(?<!\p{L})(keşf|keşif|arkeolo|fosil)/u.test(low))return 'Keşif';
 return fallback;
}
export function parseRss(xml,source){
 const items=[];
 for(const chunk of xml.split(/<item[\s>]/).slice(1,61)){
  if(items.length===PER_SOURCE)break;
  const end=chunk.indexOf('</item>');
  if(end<0)continue;
  const item=chunk.slice(0,end);
  const title=plain(tag(item,'title')).slice(0,200),description=tag(item,'description');
  const url=https(tag(item,'link'),source.host),time=Date.parse(tag(item,'pubDate'));
  const media=/<(?:media:content|media:thumbnail|enclosure)\s[^<>]*?url="([^"<>]+)"/.exec(item)
   ??/<img\s[^<>]*?src="([^"<>]+)"/.exec(description);
  const image=media&&https(media[1]);
  const text=summary(description);
  if(!title||!url||!image||!text||!Number.isFinite(time))continue;
  if(source.softwareOnly&&!SOFTWARE.test((title+' '+text).toLocaleLowerCase('tr-TR')))continue;
  items.push({time,
   // 48 bit: Dart ve JS'te kayıpsız; 100 altı gömülü haberlere ayrılmış.
   id:100+parseInt(createHash('sha256').update(url).digest('hex').slice(0,12),16),
   category:source.softwareOnly?source.category:categoryOf(title+' '+text,source.category),
   title,
   body:text+'\n\nKaynak: '+source.name,
   date:source.name+' • '+new Date(time).toLocaleDateString('tr-TR',{day:'numeric',month:'long',year:'numeric',hour:'2-digit',minute:'2-digit',timeZone:'Europe/Istanbul'}),
   url,image});
 }
 return items;
}
async function download(url,fetcher){
 const response=await fetcher(url,{redirect:'error',signal:AbortSignal.timeout(6000),headers:{'user-agent':'NeuralNews/1.0'}});
 if(!response.ok)throw Error('http_'+response.status);
 const chunks=[];let size=0;
 for await(const chunk of response.body){
  size+=chunk.length;
  if(size>MAX_BYTES)throw Error('too_large');
  chunks.push(chunk);
 }
 return Buffer.concat(chunks).toString('utf8');
}
export function createNewsFeed({fetcher=fetch,sources=SOURCES,now=Date.now}={}){
 const kept=new Map();
 let list=[],until=0,pending=null;
 async function refresh(){
  await Promise.all(sources.map(async source=>{
   try{
    const items=parseRss(await download(source.url,fetcher),source);
    if(items.length)kept.set(source.name,items);
   }catch(error){console.warn(JSON.stringify({event:'news_source_failed',source:source.name,code:String(error.message).slice(0,60)}));}
  }));
  const seen=new Set();
  list=[...kept.values()].flat().sort((a,b)=>b.time-a.time)
   .filter(item=>!seen.has(item.id)&&seen.add(item.id)).map(({time,...item})=>item);
  until=now()+TTL;
 }
 // Süre dolunca eski liste hemen verilir, yenileme arkada yürür (uygulama 8 sn bekliyor).
 return async()=>{
  if(now()>=until&&!pending)pending=refresh().finally(()=>{pending=null;});
  if(!list.length&&pending)await pending;
  return list;
 };
}
