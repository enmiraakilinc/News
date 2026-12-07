// Yonetim paneli sayfasi ve "Uygulamaya gec" baglantisi sinamasi.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {appOpenUrl,platformOf,unavailableMessage,APP_SCHEME,APP_PACKAGE,FAILED_HASH} from '../../admin-panel/app-link.js';

const page=name=>readFileSync(new URL('../../admin-panel/'+name,import.meta.url),'utf8');
const android='Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/131 Mobile Safari/537.36';
const iphone='Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148';
const desktop='Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/131 Safari/537.36';

test('android gets an intent link with the app package and a fallback back to the panel',()=>{
 const url=appOpenUrl(android,'https://158.180.38.94/admin/#eski');
 assert.match(url,/^intent:\/\/open#Intent;/);
 assert.match(url,new RegExp(';scheme='+APP_SCHEME+';'));
 assert.match(url,new RegExp(';package='+APP_PACKAGE.replaceAll('.','\\.')+';'));
 const fallback=decodeURIComponent(url.match(/S\.browser_fallback_url=([^;]+);/)[1]);
 assert.equal(fallback,'https://158.180.38.94/admin/'+FAILED_HASH);
 assert.ok(url.endsWith(';end'));
});

test('desktop and iPhone do not try to open the app and get an explanation instead',()=>{
 assert.equal(platformOf(desktop),'desktop');
 assert.equal(platformOf(iphone),'ios');
 assert.equal(appOpenUrl(desktop,'https://x/admin/'),null);
 assert.equal(appOpenUrl(iphone,'https://x/admin/'),null);
 assert.match(unavailableMessage('desktop'),/yalnızca Android/);
 assert.match(unavailableMessage('android'),/en son sürümü/);
});

test('android manifest accepts the same link the panel opens',()=>{
 const manifest=readFileSync(new URL('../../flutter_application_1/android/app/src/main/AndroidManifest.xml',import.meta.url),'utf8');
 assert.match(manifest,new RegExp('android:scheme="'+APP_SCHEME+'"\\s+android:host="open"'));
 assert.match(manifest,/android\.intent\.category\.BROWSABLE/);
 assert.match(manifest,/flutter_deeplinking_enabled"\s+android:value="false"/);
});

test('panel page has the app button, password change, ban list and a phone layout',()=>{
 const html=page('index.html'),css=page('panel.css'),js=page('panel.js');
 assert.match(html,/data-open-app/);
 assert.match(html,/id="password-form"/);
 assert.match(html,/id="bans"/);
 assert.match(html,/name="viewport" content="width=device-width, initial-scale=1"/);
 assert.match(css,/@media \(max-width: 900px\)/);
 assert.match(css,/thead \{ display: none; \}/);
 assert.doesNotMatch(css,/overflow-x:\s*auto/);
 // Her yeni acilista sifre istenir.
 assert.match(js,/sessionStorage\.getItem\(TAB_KEY\)/);
 assert.match(js,/\/admin\/api\/password/);
 assert.match(js,/\/admin\/api\/accounts\/ban/);
});
