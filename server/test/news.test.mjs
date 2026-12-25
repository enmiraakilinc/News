// RSS'ten haber listesinin güvenli ve doğru çıkarıldığını sınar.
import test from 'node:test';
import assert from 'node:assert/strict';
import {parseRss,createNewsFeed} from '../src/news.mjs';

const source={name:'Deneme',category:'Bilim',host:'ornek.com',url:'https://ornek.com/rss'};
const item=(link,extra='<media:content url="https://cdn.ornek.net/a.jpg"/>',title='Mars&#8217;ta yeni iz',body='<![CDATA[<p>Kısa <b>özet</b>.</p><script>x()</script>]]>')=>
 `<item><title>${title}</title><link>${link}</link><pubDate>Fri, 25 Dec 2026 12:00:00 +0300</pubDate><description>${body}</description>${extra}</item>`;

test('item becomes the shape the app expects, as plain text',()=>{
 const [news]=parseRss(item('https://ornek.com/a'),source);
 assert.deepEqual(Object.keys(news).filter(k=>k!=='time').sort(),['body','category','date','id','image','title','url']);
 assert.ok(Number.isSafeInteger(news.id)&&news.id>=100);
 assert.equal(news.id,parseRss(item('https://ornek.com/a'),source)[0].id);
 assert.equal(news.title,'Mars’ta yeni iz');
 assert.equal(news.category,'Uzay');
 assert.ok(!/[<>]/.test(news.body));
 assert.ok(news.body.endsWith('Kaynak: Deneme'));
 assert.equal(news.date,'Deneme • 25 Aralık 2026 12:00');
});

test('unsafe links, missing images and long text are handled',()=>{
 assert.equal(parseRss(item('http://ornek.com/a'),source).length,0);
 assert.equal(parseRss(item('https://kotu.com/a'),source).length,0);
 assert.equal(parseRss(item('https://ornek.com/a',''),source).length,0);
 assert.equal(parseRss(item('https://ornek.com/a','<enclosure url="http://ornek.com/a.jpg"/>'),source).length,0);
 const long=item('https://ornek.com/a',undefined,'Başlık','kelime '.repeat(500));
 assert.ok(parseRss(long,source)[0].body.length<340);
});

test('cache survives a failing source and refreshes only after the TTL',async()=>{
 let calls=0,fail=false,time=0;
 const fetcher=async()=>{calls++;if(fail)throw Error('down');return new Response(item('https://ornek.com/a'));};
 const feed=createNewsFeed({fetcher,sources:[source],now:()=>time});
 assert.equal((await feed()).length,1);
 await feed();
 assert.equal(calls,1);
 fail=true;time=31*60*1000;
 assert.equal((await feed()).length,1);
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal((await feed()).length,1);
 assert.equal(calls,2);
});

test('nothing reachable or an oversized response gives an empty list',async()=>{
 const down=createNewsFeed({fetcher:async()=>{throw Error('down');},sources:[source]});
 assert.deepEqual(await down(),[]);
 const huge=createNewsFeed({fetcher:async()=>new Response('x'.repeat(3*1024*1024)),sources:[source]});
 assert.deepEqual(await huge(),[]);
});

test('general tech sources keep only software news, as Yazılım',()=>{
 const tech={...source,category:'Yazılım',softwareOnly:true};
 assert.equal(parseRss(item('https://ornek.com/a',undefined,'Yeni SUV tanıtıldı','Dört çeker.'),tech).length,0);
 assert.equal(parseRss(item('https://ornek.com/b',undefined,'Yazılım güncellemesi'),tech)[0].category,'Yazılım');
});
