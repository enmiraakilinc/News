# Yapilacaklar

Son guncelleme: 7 Aralik 2026 (1.18.7+2138: Worker ve sunucu deploy edildi, kod `main` dalina gonderildi; APK onay bekliyor).

## Tamamlananlar (1.18.2)

- [x] Fotograf ve videolar "indirilebilir" / "indirilemez" olarak gonderilebiliyor.
  Indirilebilir iceriklerde her indirme gonderenden ayrica, tek seferlik izin istiyor.
  Indirilemez iceriklerde indirme istegi yok, yalnizca izleniyor.
- [x] Ek suresi "Sinirsiz" olarak uzatilabiliyor (varsayilan 2 gun ayni kaldi).
- [x] Foto, video, ses ve dosya siniri 100 MB; ders notlarinda da 100 MB.
- [x] Ders notlari: acilis efekti kaldirildi, ortak bulut okumasi ve yerel kayit
  ile daha hizli aciliyor; satir islemleri tek menude.
- [x] Sohbette "en yeni mesajlara in" dugmesi.
- [x] Mors ayari yalnizca titresim; bildirim ayarlari Mesajlar / Aramalar / Alarm /
  Diger iceriklere ayrildi. Arama hatirlatici yazisi ozellestirilebiliyor.
- [x] Sunucu deploy: yeni yazma kurallari, yonetim paneli oturumu, SQL 013,
  eski dosyalar (`watch.mjs`, `pair_login.mjs`) kaldirildi.
- [x] Web panel sifresi (`NEURAL_PANEL_PASS`) ayarlandi ve calisiyor.
- [x] `NEURAL_PUSH_SECRET` yenilendi (sunucu + Cloudflare `neural-wakeup` Worker).
- [x] Yedek env dosyasi silindi.
- [x] APK 1.18.2+2133 derlendi, sunucuya aktarildi, GitHub release `v1.18.2`
  yayinlandi, guncelleme kaydi yazildi ve guncelleme bildirimi gonderildi.

## 1.18.7+2138 hazirligi - kodda (Flutter 292/292, analiz temiz, sunucu 86/86, Worker 19/19)

Worker ve sunucu deploy edildi (7 Aralik 18:20). Kod commit edilip `origin main` dalina gonderildi.
APK, GitHub release ve sunucu yayini yapilmadi; ayri onay bekliyor.

### Commit/push (7 Aralik 2026) - yapildi
- [x] Surum `1.18.6+2137` -> `1.18.7+2138` (`pubspec.yaml`).
- [x] Kullaniciya gosterilecek notlar `docs/releases/NEXT_PUBLIC_NOTES.txt` icinde (yayin araci
  GitHub ve uygulama guncelleme ekraninda bu metni kullanir). Admin panel degisiklikleri yalnizca
  yoneticiyi ilgilendirdigi icin genel notlara yazilmadi.
- [x] Commit'e onceki oturumdaki simge, bildirim ikonu, titresim ve bildirim hizi isleri de girdi
  (daha once commit edilmemislerdi).
- [ ] Sonraki adim (onayla): APK. JDK 21 ile (`JAVA_HOME=/usr/lib/jvm/java-21-openjdk`), imzali ARM64,
  `--dart-define=NEURAL_POSTGRES_PRIMARY=true`; sonra GitHub release `v1.18.7` ve sunucu yayini.

### Deploy (7 Aralik 2026) - yapildi ve dogrulandi
- [x] Once canli Worker ayarlari okundu: degiskenler, Durable Object, cron ve uyumluluk tarihi
  `wrangler.toml` ile ayni. `wrangler deploy` -> surum `e11d7d33-04ec-4804-9d99-0015fab2a195`.
  Canli kodda `["45s", "60s", "3600s"]` var; 3 gizli anahtar (GITHUB_RELEASE_TOKEN,
  NEURAL_PUSH_SECRET, SERVICE_ACCOUNT_JSON) duruyor; `/internal/push` GET -> 405 (beklenen).
- [x] Sunucu: `python3 tools/server/deploy_admin_panel_bans.py`. Once veritabani yedegi
  (`neural-backup`) alindi, eski dosyalar `/var/lib/neural-backups/admin-panel-bans-before-20261207182032`
  altina kopyalandi. Deploy oncesi sunucudaki dosyalarin son commit ile ayni oldugu kontrol edildi.
  Gonderilenler: `server/src/{main,admin_session,admin_accounts,services}.mjs`,
  `admin-panel/{index.html,panel.css,panel.js,app-link.js}`, SQL 016 (iki yeni tablo, bos).
- [x] Dogrulama: 8 dosyanin SHA-256 ozeti yerelle ayni; `neural-api` active, yeniden baslama 0,
  kayitta hata yok. Disaridan: `/v1/capabilities` 200, `/admin/` 200 (yeni bolumler var),
  `/admin/app-link.js` 200, oturumsuz `/admin/api/{session,bans,password,accounts/ban}` -> 401,
  `/admin/logout` cerezi `Max-Age=0` ile siliyor.
- [ ] Deploy sonrasi uygulamadan henuz istek gelmedi; uygulamanin normal calismasi (engel kontrolu
  eklenen giris dogrulamasi) telefonda bir kez acilarak gorulmeli.
- [ ] Panel ilk giris: hala `NEURAL_PANEL_PASS`. Panelden sifre degistirince yalnizca yeni sifre gecer.
- Not: `neural-sync` deploy oncesinde de `inactive` idi; dokunulmadi. Sunucudaki kullanilmayan
  `src/admin.mjs` karar geregi birakildi.
- Geri alma gerekirse: yedek klasordeki dosyalar ayni yerlere kopyalanip `neural-api` yeniden
  baslatilir; Worker icin Cloudflare'de onceki surume donulur.

### Salt-okunur kontroller (sunucu ve Cloudflare'de hicbir sey degismedi)
- [x] Canli Worker (`neural-wakeup`, son yukleme 1 Aralik) indirildi: 9 dosyanin 8'i depoyla ayni.
  Yalnizca `internal_push.mjs` farkli ve canli surum daha yeniydi (hata kodlari, kayitlar,
  FCM "cihaz kayitli degil" -> 410). Depodaki eski surum deploy edilseydi sunucunun olu cihaz
  temizligi (`services.mjs` 410 bekler) bozulurdu.
- [x] Sunucudaki `/opt/neural/server/src` dosyalari SHA-256 ile karsilastirildi: `services.mjs`
  dahil 20 dosya depoyla birebir ayni. Fark: sunucuda depoda olmayan `src/admin.mjs`
  (15 Kasim, 271 satir) var; hicbir dosya onu yuklemiyor (artik dosya). Silinmedi; silmek icin
  ayrica karar gerekir.
- [x] Veritabaninda eski engelleme yapisi bulundu: `neural.admin_apply('ban')` ve `admin_banned()`
  (`accountBans/` belgeleri). Ne uygulama ne sunucu kullaniyor, 0 kayit var. Dokunulmadi.

### Worker ve sohbet bildirim omru (TTL)
- [x] Canli `internal_push.mjs` depoya alindi; izin listesine `'3600s'` eklendi
  (`45s`, `60s`, `3600s`; daha uzunu 400 ile reddedilir).
- [x] `server/src/services.mjs`: yalnizca sohbet push'u `ttl: '3600s'`. Arama ve uyandirma `60s` kaldi.
- [x] Testler: Worker'a 3600s kabul / 7200s red ve UNREGISTERED -> 410 testi; sunucuya sohbet TTL testi.
- [x] Deploy sirasi uygulandi: once Worker, sonra sunucu.

### Web admin panel
- [x] Sifre degistirme: mevcut sifre + yeni sifre (en az 10 karakter, iki kez). Yeni sifrenin scrypt
  ozeti `neural.admin_panel_auth` tablosuna yazilir (duz sifre saklanmaz). Degisince butun panel
  oturumlari kapanir; giris yalnizca yeni sifreyle olur, `NEURAL_PANEL_PASS` artik giris icin gecmez.
- [x] Her giriste sifre: cerez artik tarayici oturumu cerezi (en fazla 2 saat). Ayrica her yeni
  sekme/acilista panel eski oturumu kapatip sifre ister; ayni sekmede sayfa yenilemek oturumu korur.
  Cikista cerez silinir.
- [x] Engelleme: hesaplarda "Engelle" (istege bagli sebep), "Engellenen Hesaplar" listesi ve
  "Engeli kaldir". Engellenen hesap: sunucu API'si 401 doner, Firebase hesabi devre disi kalir ve
  acik oturum anahtarlari iptal edilir. Veriler silinmez. Yonetici hesabi engellenemez.
  Yeni tablo `neural.banned_accounts` (`server/sql/016_admin_panel_auth_and_bans.sql`; sunucu
  ilk kullanimda kendisi de olusturur).
- [x] Telefona uyum: 900px altinda tablolar karta donusur, yana kaydirma yok. Firefox ile 390px ve
  1000/1200px genislikte ekran goruntusu alinarak kontrol edildi.
- [ ] Telefonda: panel girisi, sifre degistirme, engelle/kaldir, engellenen hesapla uygulama.

### Uygulamaya gec butonu
- [x] Bulgu: sunucuda herkese acik tek web sayfasi admin paneli; ayri bir "web menusu" sayfasi yok.
  Buton admin paneline eklendi (`admin-panel/app-link.js`, tekrar kullanilabilir).
- [x] Android: `neuralscope://open` baglantisi eklendi (AndroidManifest, uygulamayi yalnizca acar,
  veri tasimaz; Flutter'a rota iletilmez). Chrome'da `intent://` adresi kullanilir; uygulama yoksa
  sayfa "Uygulama acilamadi ... Son surum" bilgisini gosterir. Masaustu/iPhone'da acma denenmez,
  aciklama gosterilir. Bos ekranda kalinmaz.
- [x] Manifest birlestirme JDK 21 ile dogrulandi. Not: sistemdeki varsayilan JDK 27 ile Gradle
  calismiyor ("27.0.1.1" hatasi); APK icin `JAVA_HOME=/usr/lib/jvm/java-21-openjdk` kullanilmali.
- [ ] Buton yalnizca 1.18.7 APK'si yuklu telefonda uygulamayi acar (eski surumde bilgi mesaji cikar).
- [x] Karar: ayri harici site yok; admin paneldeki buton yeterli.

### Temalar ve okundu isareti
- [x] Turuncu tema Instagram'in canli sicak turuncusuna yaklastirildi: vurgu `#FF7F3F`, gonderilen
  balon `#C2410C` (beyaz yazi okunur). Eski soluk `#D9855D` kaldirildi.
- [x] Soft temalar: Seftali, Nane, Leylak (acik zemin, ton soluklasmadan).
- [x] Ozel renk: tema listesinde "Ozel renk" -> hex kodu (`#FF9A76`, `#F97`) veya hazir 6 soft renk;
  gecersiz kodda "Uygula" kapali. Koyu renk secilirse koyu tema kurulur. Renk telefonda saklanir.
  Sohbet ve haber tema secicisinde var.
- [x] "Okundu": `✓✓ Okundu` WhatsApp gibi mavi ve kalin. Her temada gonderilen balona gore mavi tonu
  secilir; butun temalarda kontrast en az 4.5 (testle denetleniyor). Gonderildi/Iletildi eski renkte.
- [ ] Telefonda: turuncu ve soft temalar, ozel renk, okundu rengi.

### Mesaj ekraninda klavye ve gonderme akiciligi
- [x] Klavye animasyonunda her karede butun yazma kutusu yeniden kuruluyordu; artik yalnizca
  klavye boslugunu veren kucuk parca kuruluyor (satir siniri yalnizca klavye acilip kapaninca degisir).
- [x] Gonderirken yanit yokken bile butun sohbet ekrani yeniden kuruluyordu; kaldirildi.
  Basarili gonderimde 3 yerine 1 yeniden kurulum.
- [x] Mesaj listesi: fotograf listesi, mesaj haritasi ve "okunmamis" cizgisi yalnizca yeni mesaj
  listesi gelince hesaplanir; okunmus/kendi mesajlar icin her cizimde okundu kaydi denenmez.
- [ ] Olcum telefonsuz yapilamadi; telefonda klavye acma/kapama ve gonderme hissi denenmeli.

## Simge, bildirim ikonu, mesaj bildirimi hizi - kodda (Flutter 285/285, analiz temiz, Kotlin + kaynak derlemesi OK)

APK uretilmedi, sunucuya deploy yapilmadi (onay bekliyor). Ayrinti: `docs/APP_ICON.md`.
- [x] Uygulama simgesi: eskiden yalnizca duz PNG vardi (uyarlanabilir simge yoktu, koseler beyaz).
  Daire/damla seklinde launcher'lar resmi kucultup beyaz cerceveye koyuyor ya da kenari kesiyordu.
  Simdi Android 8+ icin uyarlanabilir simge: koyu zemin + amblem ve "NEURALSCOPE" yazisi 66dp guvenli
  alanin icinde (daire, kare, yuvarlatilmis kare onizlemeleriyle kontrol edildi). Android 13+ temali
  simge icin tek renk katman. Android 7 icin seffaf koseli kare ve ayri yuvarlak simge
  (`roundIcon` artik `ic_neural_round`). Uretim betigi: `tools/app_icon/make_launcher_icons.py`.
- [x] Bildirim ikonu (kok sebep): kucuk ikon olarak renkli, tamamen opak kare simge
  (`@mipmap/ic_neural`) veriliyordu. Android kucuk ikonu yalnizca saydamliktan cizdigi icin cubukta
  bos/beyaz kare gibi gorunuyordu. Simdi tum bildirimler (mesaj, arama, Dart tarafi yerel bildirimler)
  beyaz, saydam zeminli vektor `@drawable/ic_stat_neural` kullanir, vurgu rengi turkuaz.
  FCM varsayilan ikon/renk ayari manifeste eklendi. Kanallar ve ayarlar degismedi.
- [x] Mesaj hizi karsilastirmasi (HesapMakinesi yalnizca okundu): onlarda push `notification` yuklu
  gidiyor, sistem uygulamayi hic baslatmadan gosteriyor; omur (ttl) varsayilan (4 hafta); Firebase
  dogrudan FCM'e gonderiyor. Bizde: yalnizca veri (data-only) push, uygulamanin servisi baslayip
  gosteriyor; `ttl` 60 sn (telefon 60 sn'den uzun Doze/cevrimdisi kalirsa bildirim hic gelmiyor);
  her push sunucu -> Cloudflare Worker -> FCM ek atlamasi ve her push icin yeni Durable Object.
  Sunucuda bekletme/zamanlayici/toplama YOK; push mesaj kaydedilir kaydedilmez gonderiliyor.
- [x] Telefon tarafi hizlandirma (davranis degismeden): bildirim artik varis kaydindan once
  gosteriliyor; "Mesajlar" kanali her mesajda silinip yeniden kurulmuyor, yalnizca yoksa kuruluyor.
- [x] Sohbet `ttl` 60 sn -> 1 saat: kodda yapildi (1.18.7 bolumune bak). Deploy onay bekliyor.
- [ ] Karar bekliyor (daha buyuk degisiklik): HesapMakinesi gibi `notification` yuklu push. Hizli ama
  "sohbet aciksa gosterme", "sadece titresim" ve mesaj bildirimi anahtari telefonda uygulanamaz hale
  gelir; bu kurallar sunucuya tasinmadan yapilmamali.
- [ ] Not: mesaj bildirimi sabit numarayla (898) gosteriliyor; yeni mesaj oncekinin yerine geciyor.
- [ ] Telefonda: simge (ana ekran, uygulama cekmecesi, temali simge), mesaj ve arama bildiriminde
  cubuktaki ikon, mesaj bildiriminin gelis suresi.
- [x] "Sadece titresim" calismiyor (kok sebep): titresim kullanim turu belirtilmeden caliniyordu.
  Android, arka plandaki uygulamanin (mesaj push'u gelince calisan servis) boyle titresimini
  sessizce yok sayar. Uygulama aciksa titriyor, kapali/arka plandaysa titremiyordu.
  `MorseVibration.kt` artik "bildirim" turunde titresir (Android 13+ VibrationAttributes, eskilerde
  AudioAttributes). Telefonun bildirim titresimi ayarina ve Rahatsiz Etmeyin moduna uyar. Kotlin OK.
- [ ] Karar bekliyor: mesaj disi icerikler (mektup vb. arka plan kontrolu) Dart arka plan
  isleminden `app/morse` kanalini cagiriyor; bu kanal yalnizca acik uygulamada (MainActivity) kayitli.
  Arka planda kanal bulunamiyor, yedek `HapticFeedback` arka planda titretmiyor. Cozum: kanali tum
  Flutter motorlarina kaydeden kucuk yerel eklenti (MainActivity'deki kayit oraya tasinir).
- [ ] Telefonda: uygulama kapaliyken "Sadece titresim" acik, karsidan mesaj -> titremeli.

## Surum 1.18.6+2137 (2026-12-07)

- [x] Sunucu deploy gerekmedi (sunucu degisikligi yok).
- [x] APK 1.18.6+2137 (46.7 MB, imza c9419e64..., sha256 0fa80d8d...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.6`, guncelleme kaydi ve bildirimi.
- [ ] Iki telefonda: sayac, PIN degistirme, gizli kelime, arama, sohbet bildirimleri, uyandirma,
  bildirim anahtarlari, alt menu ustunde kalan yazilar.

## "Bu islem icin gerekli izin kapali" her yerde - kok sebep bulundu, kodda (Flutter 285/285, Kotlin OK)

Belirti (1.18.5, iki telefonda): sayac acilmiyor (yukleniyor), PIN yalnizca 1703 ve degismiyor,
gizli kelime girisi / aramalar / sohbet bildirimleri "izin kapali" diyor, bildirim anahtarlari soluk.
- [x] Kok sebep: sohbet bildirimi gelince Android tarafi Flutter ayar deposuna bir kume (StringSet)
  yaziyordu (`flutter.chat_push_receipt_ids`, 1.17.18'den beri). shared_preferences eklentisi bunu
  listeye cevirip kaydediyor; kume tek elemanliysa Kotlin `Collections$SingletonList` uretiyor ve
  eklentinin guvenlik filtresi sonraki her okumada bunu reddediyor. Sonuc: TUM ayarlar okunamiyor;
  taninmayan bu telefon hatasi ekranda "gerekli izin kapali" diye gorunuyordu. Ayrica servis o kaydi
  tekrar okurken cokuyordu (habere atilmanin olasi bir sebebi). Java ile bilgisayarda dogrulandi.
- [x] Onarim: `FlutterPrefsRepair` uygulama ve bildirim servisi acilisinda (Flutter baslamadan)
  bozuk liste kayitlarini okunur bicime cevirir; okunamayan yalnizca o anahtar kaldirilir. PIN ve
  diger ayarlar korunur.
- [x] Tekrar olmamasi: bildirim kimlik listesi artik ayri dosyada (`chat_push_receipts`).
- [x] Yaniltici metin: taninmayan telefon hatasi artik "izin kapali" demez; hata Ayarlar > Son kapanma
  nedenleri > Son hatalar'a yazilir. Gercek izin uyarilarinda "Ayarlar" dugmesi izin sayfasini acar.
- [x] Alt menu: Android 15+ tam ekran cizimde sayfalar uc dugmeli menunun altinda kaliyordu; tum
  sayfalar menunun ustunde tutulur (menu alani siyah).
- [ ] Telefonda: guncellemeden sonra sayac, PIN degistirme, gizli kelime, aramalar, sohbet
  bildirimleri, uyandirma ve bildirim anahtarlari denenecek.
- Not (sunucu, salt okuma): son 3 saatte 8 kez `chat_notification_push_failed http_410` (eski/gecersiz
  bir bildirim kaydi). Sunucuda baska hata yok.

## Surum 1.18.5+2136 (2026-12-07)

- [x] Sunucu deploy gerekmedi (sunucu degisikligi yok).
- [x] APK 1.18.5+2136 (46.7 MB, imza c9419e64..., sha256 79939e1d...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.5`, guncelleme kaydi ve bildirimi.
- [ ] Telefonda: PIN + "Yorum yap" (bir sure gizli alanda kaldiktan sonra da), beyaz yanip sonme yok,
  Ayarlar > "Son kapanma nedenleri" ve "Son hatalar" bolumu.

## Beyaz yanip sonme, bir sure sonra habere atilma, PIN tepkisiz - kodda (Flutter 279/279, Kotlin OK)

Belirti (telefon, 1.18.4): habere/yorumlara basinca beyaz yanip sonme ve "baska sayfaya gecer gibi";
guncellemeden hemen sonra duzgun, bir sure gizli alanda kalinca haber sayfasina atiyor, sonra PIN +
"Yorum yap" tepki vermiyor. Kullanici: "sayac falan mi kurdun?"
- [x] Kontrol: gizli alanda bekleyince habere donduren zamanlayici/kod yolu YOK (sayacin tek
  zamanlayicisi gece 00.01'de gun sayisini yeniler). Ekranin bastan kurulmasi yalnizca hesaba
  giris/cikista (orada gizli alan acik kaliyor). Habere atilmanin en olasi sebebi: Android
  uygulamayi kapatip yeniden baslatiyor (bellek, cokme, arka plan); yeniden baslayan uygulama
  her zaman haberden acilir.
- [x] Teshis: Ayarlar > "Son kapanma nedenleri" (Android'in kendi kaydi: bellek / cokme / donma /
  kullanici). Kullanici habere atildiginda buna bakacak.
- [x] Beyaz yanip sonme / "yeniden yukleniyor gibi": Android pencere arka plani koyu (#171923), beyaz
  oradan gelmiyor. Varsayilan sayfa gecisi (yakinlasma) arkayi uygulamanin acik temasinin yuzey
  rengiyle ciziyor ve sayfanin anlik goruntusunu gosterip sonra canli sayfaya geciyordu. Haber
  sayfalari artik yalnizca haber temasinin rengiyle kayarak acilir; haber resimleri onceden
  bellege alinir. Testli. Not: kullanicinin telefonundaki 1.18.4'te bu duzeltme yok (APK bekliyor).
- [x] PIN tepkisiz: PIN artik her zaman ekrandaki (canli) giris ekranina iletilir ve gecis uygulamanin
  ana gezginiyle yapilir; eski bir sayfaya/giris ekranina bagli kalmis yorum sayfasindan da calisir.
  Testli.
- [x] Asil sorun (kullanici): PIN yazip "Yorum yap" hicbir sey yapmiyor. 1.18.4 kodunda bulunan yol:
  gecis, yorum sayfasini acan ESKI giris ekraninin baglamiyla yapiliyordu; o ekran artik agacta
  degilse gezgin bulunamiyor, hata atiliyor, klavye kapaniyor ama kutu temizlenmiyor ve gecis
  olmuyor ("basilmiyor" gibi). 1.18.4'ten sonra duzeltildi (canli giris ekrani + ana gezgin).
- [x] Guvence: gecis hata verirse "Islem tamamlanamadi. Yeniden dene." uyarisi; hata telefonda
  saklanir (`ErrorLog`, hicbir yere gonderilmez) ve Ayarlar > "Son kapanma nedenleri" > "Son hatalar"
  bolumunde gorunur. Testli.
- [ ] Telefonda deneme (1.18.5); calismazsa "Son kapanma nedenleri" penceresindeki kayitlar bildirilecek.
- [ ] Karar: Android uygulamayi kapatip actiginda gizli alan acik kalsin mi (ornek: 10 dakika)? Su an
  her yeniden baslangicta PIN isteniyor (bilincli gizlilik).

## Gizli ekrandayken yorum sayfasina atilma - kodda (Flutter 276/276)

Belirti (telefon): gizli ekrandayken yorum yap sayfasi one geliyor; PIN yazip "Yorum yap" gitmiyor.
Telefon bagli degil; tam uygulama yapisiyla test edildi, tek yorum sayfasinda akis calisiyor.
- [x] Sebep (en olasi): haber kartina hizli iki dokunus iki yorum sayfasi aciyordu; PIN biriyle
  kapaninca digeri gizli ekranin ustunde kaliyordu. Duzeltme: kart bir yorum sayfasi acikken
  ikinciyi acmaz.
- [x] Guvence: gizli alan acikken ekranda kalan her yorum sayfasi kendini kapatir
  (`privateAreaOpen`); PIN ile gecis zaten tum haber sayfalarini kapatiyor (1.18.4).
- [x] Testler: cift dokunusta tek sayfa + PIN ile sayac; ustte kalan yorum sayfasinin kapanmasi.
- [ ] Telefonda: yuklu surumun 1.18.4 oldugu kontrol edilmeli (1.18.3'te gecisi yorum sayfasi
  yapiyordu). Devam ederse USB hata ayiklama ile log.

## Surum 1.18.4+2135 (2026-12-07)

- [x] Sunucu deploy: SQL 015 (`neural.admin_list_accounts`), `admin_accounts.mjs`, `admin-panel/panel.js`.
  Yedek: `/var/backups/neural-predeploy-20261207-011620.tgz`. API rolu 8 hesap goruyor; servis `active`.
- [x] APK 1.18.4+2135 (46.7 MB, imza c9419e64..., sha256 44117ad3...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.4`, guncelleme kaydi ve bildirimi.
- [ ] Telefonda: 1703 + "Yorum yap", kasa hizi, panelde hesaplar ve sifre sifirlama onayi, ucak modu.

## "Yorum yap" beyaz yanip sonme ve tepkisiz dugme - kodda (Flutter 269/269)

Belirti (telefon): 1703 + "Yorum yap" -> ekran beyaz yanip sonuyor, detay sayfasinda kaliyor;
orada tekrar "Yorum yap" hicbir sey yapmiyor. Telefon bagli degil; log alinamadi.
- [x] Beyaz yanip sonme: klavye kapanirken pencere yeniden ciziliyor. Kutu temizleniyor, ama gecis
  detay sayfasinin kendini kapatmasina bagliydi; kapanmazsa kullanici bos kutulu detayda kaliyordu.
  Duzeltme: gecisi giris ekrani yapiyor (ustteki tum haber sayfalari kapanir, sayac acilir).
- [x] Tepkisiz dugme: kutu bosken kod sessizce cikiyordu. Artik "Once yorumunu yaz." uyarisi.
- [x] Yorum duzenleme penceresine PIN: pencerenin yazi denetleyicisi sabit 300 ms sonra yok
  ediliyor, pencere kapanmadan yok edilirse hata olup gecis yarida kaliyordu (testte yakalandi).
  Denetleyici artik pencereyle birlikte yok ediliyor.
- [x] Testler: giris ekranindan 1703, duzenleme penceresinden 1703, bos kutu uyarisi, hesap
  degisiminde gizli alanin acik kalmasi.
- [ ] Telefonda deneme (yeni APK ile). Devam ederse adb ile log.
- [x] PIN penceresi yalnizca 4 rakam kabul ediyor (nokta/tire/harf yazilamaz, 4'ten fazlasi kesilir,
  eksik giriste uyari). Testli (`pin_change_test.dart`).

## Bildirim gizleme, 1703 cihaz akisi, panel sifre sifirlama - kodda (Flutter 267/267, sunucu 76/76)

- [x] 1. Gizli resimler / ortak dilekler / ozel gunler bildirimleri silinmedi: `kSuspendedContentNotifs`
  ile kapali (eskiden acik olsa da), ayar dugmeleri ve "Bildirim yazisi" kalem dugmeleri gizli.
  Listeden cikarilinca geri acilir. Kirmizi "+N" isaretleri ayni.
- [~] 2. 1703 + "Yorum yap": telefon bagli degil (adb bos), cihaz gozlenemedi. Testte olmayan fark
  bulundu: Sohbetlerden sifreyle hesaba giris uygulama agacini yeniden kuruyor ve kullaniciyi haber
  sayfasina atiyordu (1703 yeniden gerekiyordu). Duzeltildi: ayni calismada gizli alan acik kalir.
  Testli. Telefonda belirti devam ederse adb ile log alinacak.
- [x] 3. Panel sifre sifirlama: tek kayit (6 Aralik 21:43) eski e-posta yolundan `sent` ve uid'siz;
  buton yalnizca `pending`+uid'de cikiyordu, kullanici adi da satir guvenligi yuzunden bos. Duzeltme:
  pending/sent/error hepsi "Bekliyor" ve tek tikla "Onayla (sifre 000000)"; uid yoksa hesap giris
  e-postasindan bulunur; ad hesap listesi fonksiyonundan. Sunucuda geri alinan islemde denendi.
- [x] 3b. `melek_daisy`: kodda, ayarlarda ve veritabaninda sifre yok (yalnizca sayac tasima kodu).
  Sifreler Firebase Auth'ta geri cevrilemez ozet olarak durur; kurtarilamaz. Yol: panelden 000000.

## Panel hesaplari, kasa hizi, bildirim ayarlari, 1703 akisi - kodda (Flutter 266/266, sunucu 73/73)

- [x] 1. Web paneli hesap listesi bos: API veritabani rolu (`neural_api`) satir guvenligi yuzunden hesap
  belgelerini goremiyordu (sunucuda dogrulandi: API rolu 0, yetkili rol 8 hesap). Duzeltme:
  `server/sql/015_admin_account_list.sql` (yalnizca liste alanlarini donduren fonksiyon) +
  `admin_accounts.mjs`. Sunucuda geri alinan islemde denendi: 8 hesap. Deploy'da SQL uygulanacak.
- [x] 2. Gizli kasa yavas: 10 resim x ~610 KB her acilista sunucudan indiriliyor, hepsi cozulmeden
  hic biri gosterilmiyordu. Duzeltme: sifreli kopya telefonda (`hidden_vault_cache.dart`), acilista
  hemen gosterim, resim resim cozme, bellekte cozulmus kopya, tazeleme arka planda.
- [ ] 3. Bildirim ayarlari: "Diger icerikler" acilir bolumu duz listeye cevrildi (guncelleme ve
  depolama uyarilari acilip kapatilabilir). Gizli resimler / ortak dilekler / ozel gunler bildirimlerinin
  silinmesi ONAY BEKLIYOR (silme kurali).
- [~] 4. 1703 + "Yorum yap": kodda akis calisiyor (yeni test: sayac ekrani aciliyor, yorum kaydedilmiyor).
  Telefonda gorulen belirti yeniden uretilemedi. Klavyenin ekledigi gorunmez karakter / farkli rakam
  bicimi PIN'i bozmasin diye karsilastirma saglamlastirildi. Kullanicidan tam belirti istenecek.

## Surum 1.18.3+2134 (2026-12-07)

- [x] Sunucu deploy: `services.mjs` ve `presence.mjs`. Yedek: `/var/backups/neural-predeploy-20261207-000058.tgz`.
  Servis `active`, `api_started`, ilk 3 dakikada hata yok.
- [x] APK 1.18.3+2134 derlendi (46.6 MB, imza c9419e64..., sha256 fac5e9e8...), sunucuya aktarildi.
- [x] Commit, GitHub push, release `v1.18.3`, guncelleme kaydi ve bildirimi (sonuc asagidaki ozette).
- [ ] Telefonda deneme (asagidaki bolumlerdeki "telefonda denenecek" maddeleri), ozellikle ucak modu:
  1. Internet acikken sohbeti ac, 1-2 dakika bekle (ekler arka planda iner; Wi-Fi'de video dahil).
  2. Ucak modunu ac, uygulamayi tamamen kapatip yeniden ac.
  3. Sohbette son 200 mesaj gorunmeli; foto, video, belge ve sesli mesaj acilmali.
  4. Acilmayan varsa: tur (foto/video/ses/belge), boyut ve hata yazisini not et.

## Telefon testi sonrasi (1.18.2) - kodda duzeltildi, telefonda denenecek

Durum: duzeltmeler kodda, testler geciyor. Yeni APK ve deploy henuz yapilmadi.

- [~] 1a. Ilk acilista hesap hata mesaji. Kesin metin bilinmiyor; iki guclu aday duzeltildi:
  baslatma ekrani artik hata gostermiyor (asagida), gizli alana giriste calisan
  "gizli kelimeyle giris" hazirligi hatasini ekrana basmiyor, sessizce yeniden deniyor.
  Telefonda hala cikarsa mesajin tam metni gerekli.
- [x] 1b. Yorum (PIN) sonrasi "Baslatma tamamlanamadi / Bildirimler olmadan devam et":
  `StartupGate` hata/zaman asiminda artik uygulamayi acar, bildirim baslatmasini arka
  planda yeniden dener; hesap degisiminde uygulama yeniden kurulsa da tekrar beklemez.
- [x] 2. Sohbet hizi: sohbet listesi ve mesajlar hesaba ozel yerel onbellekten aninda
  aciliyor, sunucu yaniti gelince yalnizca degisenler guncelleniyor. Hata gelince akisi
  her karede bastan kuran dongu, 5 sn sonra tek denemeye cevrildi.
- [x] 3a. Bildirimler: sunucu kaydinda bu hesabin sohbet cihaz kaydi 13 Kasim'dan kalmaydi;
  21:29-21:33 bildirimleri olu token'a gitti (FCM 410). Duzeltmeler:
  telefon kaydi her acilista ve uygulamaya donuste (10 dk'da bir) tazeliyor; sunucu en
  yeni kaydi once deniyor, "kayitli degil" (404/410) token'lari bir daha denemiyor;
  mesaj kanali yuksek oneme (`chat_messages_v3`) tasindi, ustte acilir ve cubuga duser.
- [x] 3b. Titresim: push kaydi yalnizca "Mesaj bildirimleri" acikken yapiliyordu, bu yuzden
  "Sadece titresim" hic tetiklenmiyordu. Kayit artik ikisinden biri acikken yapiliyor.
- [x] 4a. Ligler sonrasi bosluk: "Kendi alanin" ekraninda Sohbetler tam genislikte,
  diger dort ozellik bosluksuz 2x2 izgarada.
- [x] 4b. Ayarlar: "Bildirimler" ve "Uygulama" basliklari; tek dokunusla tum bildirimleri
  kapatan "Yalnizca alarm bildirimleri" en ustten bolum sonuna alindi ve onay soruyor.
  Hicbir ayar silinmedi.
- [x] 4c. Tarayici: geri tusu once sayfa gecmisinde geri gidiyor; tel/mailto/harita/uygulama
  baglantilari telefonda aciliyor; tek sayfa sitelerde geri/ileri dugmeleri guncelleniyor;
  indirme hata mesajlari sade.

Deploy gerektirenler: `server/src/services.mjs` (cihaz siralama, olu token atlama).

## Son gorulme ve durum etiketleri - kodda duzeltildi, telefonda denenecek

- [x] "Oyunda" takili kalma: etiket oyun adini canli akisin (gecikebilen) kaydindan,
  cevrimici bilgisini en yeni sunucu kaydindan okuyordu. Artik ikisi de ayni, en yeni
  kayittan aliniyor; cevrimici degilse oyun adi hic gosterilmiyor.
- [x] Gec guncellenme: sunucu son 30 sn icinde yazilmis kaydi atladigi icin kayit ~40 sn'de bir
  tazeleniyordu (cevrimici esigi 45 sn). Esik 15 sn'ye indi, kayit her 20 sn'de tazeleniyor.
  Karsi taraftaki etiket de artik 20 sn'de bir sunucudan okunuyor.
- [x] Haber sayfasindayken durum "Giriste" gorunuyor; oyun acilirsa oyun adi once gelir.
- [x] Testler: `test/presence_label_test.dart` (Cevrimici, Giriste, oyunlar, bilinmeyen etkinlik,
  eski kayit, son gorulme) ve `server/test/presence.test.mjs`.

Deploy gerektirenler: `server/src/presence.mjs` ("Giriste" izni, 15 sn esik). Bu dosya yeni
APK'dan once deploy edilmeli; yoksa haber sayfasindayken durum kaydi reddedilir.

## Genel kontrol (sohbet, karsilastirma, tarayici, ekran koruma) - tamamlandi

- [x] Sohbet sunucu tarafi olculdu: son 100 mesaj ~110 KB, sorgu ~11 ms. Gec acilmanin nedeni
  telefonun onbellegi kullanmamasiydi (duzeltildi). Onbellekle acilis ve "onbellekten sonra
  gelen gecici hata ekrani bozmaz" davranisi icin yeni testler eklendi (`open_stream_test.dart`).
- [x] melek_daisy / melekim: 5 sohbetin (2 ortak) kayitlari saglam; baslik, uyeler ve adlar
  dogru, gizlenmeye yol acacak eksik alan yok. Iletim ve bildirim sorunu olu cihaz kaydiydi
  (onceki turda duzeltildi; sunucu deploy'u gerekiyor).
- [x] Karsilastirma: cevrimici penceresi 45 sn'den 60 sn'ye cikti (referansta 120 sn); tek
  geciken sinyal durumu "Az once"ye dusurmez.
- [x] Tarayici ve `BrowserFilesBridge.kt`: indirme yalnizca uygulama klasorunden ve 200 MB ile
  sinirli paylasiliyor, APK kurulumu izin kontrolu yapiyor. Sorun yok.
- [x] Ekran goruntusu / kayit engelleme: uc etkinligin ucu de korumali, korumayi kaldiran kod
  yok, tarayici ayni pencerede oldugu icin korumali. `test/screen_protection_test.dart` bunu
  sabitliyor.
- [ ] Onay bekliyor: `BrowserFilesBridge.kt` icindeki PDF gosterici (pdfPageCount/renderPdfPage)
  artik hicbir yerden cagrilmiyor (onu kullanan ekran onceden silinmis). Silinirse bir sey
  bozulmaz; istenirse tarayicida indirilen PDF'leri uygulama icinde gostermek icin yeniden
  baglanabilir.

## PDF, ekran koruma, internetsiz 200 mesaj - kodda yapildi, telefonda denenecek

- [x] PDF: `pdf_viewer_screen.dart` eklendi; tarayicida indirilen PDF uygulama icinde aciliyor
  (Android PdfRenderer, `BrowserFilesBridge.kt`). Testli.
- [x] Ekran koruma: `SecureScreen.disable()` artik korumayi yeniden aciyor, tek cagrisi enable oldu;
  testler kapatma/atlama yolu olmadigini dogruluyor.
- [x] Internetsiz: sohbet son 200 mesajla aciliyor ve onbellege yaziliyor; sesli mesajlar da sifreli
  saklaniyor; internet yokken suresi dolmamis yerel kopya oynatiliyor; son 200 mesajin ekleri
  arka planda indiriliyor (Wi-Fi 25 MB'a kadar video dahil, mobil veride 5 MB'a kadar foto/ses/belge);
  disk sifrelemesi ayri is parcaciginda.
- [x] Kotlin derlemesi (yeni `app/network` kanali) basarili; sunucu testleri 71/71.
- [x] Bekleme surelerinin aciklamasi kullaniciya raporlandi.
- [ ] Telefonda internetsiz deneme (ucak modu: son 200 mesaj, foto, video, belge, sesli mesaj).

## Acik isler

- [ ] Yeni surumu gercek telefonda dene: indirilebilir/indirilemez gonderim,
  indirme izni, "Sinirsiz" sure, 100 MB'a yakin video, ders notlari, mors titresimi.
- [ ] Sohbet push omru (`ttl`) 60 saniye. 1 saate cikarmak istenirse once
  `free-wakeup-worker/internal_push.mjs` icindeki ttl kontrolu genisletilip
  Worker deploy edilmeli, sonra `server/src/services.mjs` degistirilmeli.
- [ ] Sunucudaki deploy oncesi yedek: `/var/backups/neural-predeploy-20261206210453.tgz`
  (eski push anahtarini da iceriyor). Yeni surum sorunsuz calisinca silinebilir.
- [ ] Sunucuda `/opt/neural/server/src` icinde eski `.bak` / `.backup` dosyalari
  birikmis; onayla temizlenebilir.
- [ ] `tools/telegram-cloud-bot`: canli Worker yanit veriyor ve testler geciyor; Telegram
  ve PC ajani baglantisi buradan dogrulanamadi (gizli anahtarlar Cloudflare'da).
- [ ] Yayin araclari (`tools/releases/build.ps1`, `publish.py`) Windows'a gore yazili;
  Linux'ta derleme elle yapildi. Istenirse Linux surumu yazilabilir.
- [ ] Canli `neural-wakeup` Worker, depodaki `free-wakeup-worker` kodundan farkli (canli surum
  FCM hatalarini kod olarak donduruyor, depodaki donmuyor). Depodaki kod deploy edilmeden
  once canli surumle esitlenmeli, yoksa geri gidis olur.
- [ ] Cloudflare (wrangler) oturumunda `billing:write` izni eksik uyarisi var;
  is engellemiyor, istenirse `wrangler login` ile yenilenir.
