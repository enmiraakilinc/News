# Yapilacaklar

Son guncelleme: 12 Aralik 2026. Surum 1.18.7+2138 yayinlandi (GitHub release, sunucu,
guncelleme kaydi ve bildirimi). 1.18.8+2139 icin ilk APK derlendi ama sonra tema listesi,
okundu, "Haberlere gonder", bildirim, tek uygulama karti ve ders notlarina belge ekleme geldi.
Guncel 1.18.8+2139 APK derlendi (`artifacts/releases/1.18.8/`, SHA-256 9a83228a...ad42881,
imza dogrulandi). Commit/push yapildi (onayli, 7 Aralik 2026, `origin main`; APK'lar commit'e
girmedi). Sunucu kurali (`server/src/write_policy.mjs`) yayinlandi (onayli, 7 Aralik 2026 21:00).
GitHub release `v1.18.8` acildi (onayli, 7 Aralik 2026; universal + arm64 APK).
1.18.9+2140 tamamen yayinlandi (7 Aralik 2026): APK, commit/push, sunucu+panel deploy, GitHub
release `v1.18.9`, uygulama ici guncelleme kaydi ve bildirimi. 1.18.8 icin ayri guncelleme
bildirimi yapilmadi; kullanicilar dogrudan 1.18.9'a gecer. Telefonda deneme bekliyor.

Kural: yeni istekler geldikce bu dosya guncellenir; biten veya gecerliligini yitiren maddeler
"Aktif isler" bolumunden cikarilir (CLAUDE.md, kural 5).

## Aktif isler

### Medya indirme ve sikistirma (31 Aralik 2026) - kodda, TEST EDILMEDI
- Sesli mesaj, belge ve fotograf onizlemesi dokununca iner; video indirmesi iptal edilebilir; fotograf JPEG 80;
  yuksek bit hizli video mevcut media3 Transformer ile yeniden sikistirilir.
- [ ] flutter analyze + flutter test, Kotlin derlemesi, telefonda deneme (video kucultme, iptal).

### Internet harcamasini azaltma (31 Aralik 2026) - kodda, TEST EDILMEDI
- Fotograf uzun kenar 1920; foto/video yalnizca dokununca iner; anlik cekim de saklanir; ic ice son gorulme
  oturumu tek sinyal; harf ekrani yoklamasi 60 sn; arka planda son gorulme okunmaz.
- [ ] flutter analyze + flutter test, telefonda deneme (fotograf kalitesi, cevrimici gostergesi).

### Sunucu kesintisinde mesaj kaybolmasi (30 Aralik 2026) - kodda, TEST EDILMEDI
- [ ] flutter analyze + flutter test (yeni: test/server_outage_test.dart), telefonda sunucu kapaliyken deneme.

### Yetkilendirme ve web panel erisimi (26 Aralik 2026) - kodda, TEST EDILMEDI
- Kisiye basili tutunca "Yetkilendir", tam sayfa yetki secimi, `webPanel` + bolum izinleri; panele uygulamadan
  tek kullanimlik biletle girilir, sifreyle giris yalnizca SSH tunelinde.
- Sunucu ve `admin-panel/` yayini gerekiyor (APK ile birlikte); onay bekliyor.
- Bilgisayardan giris: Ayarlar > Guvenlik > "Bilgisayardan giris kodu" (tek kullanimlik, 3 dakika). Testler
  (`server/test/panel-code.test.mjs`, `test/panel_code_test.dart`) calistirilmadi.

### Fotograf hatirlatmasi ve kalp rengi (26 Aralik 2026) - kodda, TEST EDILMEDI
- Acik fotografta saat simgesi: secilen fotograf icin 1 gun once yerel bildirim; karsi taraf sure uzatma
  isteyebilir (`chatMedia.extendRequestedFor`), sahibi sohbete girince gorur.
- "Aklimdasin" kalp rengi kisi ayrintisindan secilir (varsayilan kirmizi).
- Ikisi de sunucu yayini ister (`write_policy.mjs`, `services.mjs`); onay bekliyor.

### Gizli kod, haberlere gonder, balon (26 Aralik 2026) - kodda, TEST EDILMEDI
- Gizli sohbet kodu harf/rakam karisik; gizli alan Ayarlar > Guvenlik'ten belirlenir/degisir (eski kod sorulur).
- "Haberlere gonder" sohbetin uc nokta menusunde; izin veren hedefi secer (yalnizca o telefonda saklanir).
- Mesaj balonu HesapMakinesi olculerine yaklastirildi. Sunucu yayini gerekmiyor.
- [ ] `flutter analyze` ve `flutter test`, telefonda deneme.

### Tema ozellestirme (26 Aralik 2026) - kodda, TEST EDILMEDI
- Ayri sohbet ve gizli bolum arka plani, tam sayfa tema ekrani, ustte renk kodu, kose ve doygunluk duzeltmeleri.
- [ ] `flutter analyze` ve `flutter test`; telefonda dene. Sunucu yayini gerekmez.
- Onaylanan dort ayar kodda: dugme rengi, ust cubuk/yazi kutusu rengi, iki renkli sohbet zemini, balon
  seffafligi (`test/theme_extras_test.dart`). Calistirilmadi.

### Panel: guncelleme mesaji (26 Aralik 2026) - kodda, TEST EDILMEDI
- Surum notlarindan veya bos metinden, secilen birebir sohbetlere yonetici adiyla mesaj.
- [ ] `cd server; npm test` ve `node --check src/admin_message.mjs`.
- [ ] Sunucu .env: FIREBASE_API_KEY. API + admin-panel/ yayini (onayla). SQL yok.
- [ ] Uygulamadaki (telefonda) gizli sohbetler panelin alici listesinde gorunur; karar ver.

### 1.20.1: sohbet sabitleme ve gizleme (26 Aralik 2026) - kodda, TEST EDILMEDI
- Basili tut: Sabitle / Gizle. Gizli sohbet, arama kutusuna gizli kod yazilinca gorunur.
- [ ] flutter analyze + flutter test (`test/chat_widgets_test.dart`), Kotlin derlemesi.
- [ ] Telefonda dene. Sunucu yayini/SQL gerekmiyor.

### Ders notlari: tarama, "Yeni", sure hatirlatmasi, internetsiz (26 Aralik 2026) - kodda, TEST EDILMEDI
- Kamerayla tarama -> PDF (`course_scan.dart`), "Yeni" isareti, 1 gun once bildirim
  (`course_expiry.dart`, varsayilan kapali), ortak ders klasorunu indirme (`course_offline.dart`).
- `timezone` pubspec'e eklendi; manifest alicilari ve R8 kurallari eklendi.
- [ ] flutter pub get, flutter analyze, flutter test (yeni: `test/course_study_extras_test.dart`).
- [ ] Telefonda deneme (release APK'da zamanlanmis bildirim dahil). Sunucu yayini/SQL gerekmiyor.

### Mesaj menusu ve coklu secim (26 Aralik 2026) - kodda, TEST EDILMEDI
- Basili tut = sec; saga kaydir = yanitla; sola kaydir = menu. "Kendimden sil" eklendi.
- [ ] flutter analyze + flutter test, server npm test.
- [ ] Sunucu yayini: `server/src/write_policy.mjs` (kendi mesajini kendinden gizleme). SQL yok. Onay gerekiyor.

### Sunucu yavaslik taramasi (26 Aralik 2026) - kodda, TEST EDILMEDI
- `server/sql/028_sent_order.sql` (mesaj sirasi indeksi), `query.mjs`, `watch_delta.mjs`.
- [ ] server npm test.
- [ ] Onayla sunucuya uygula: once 028, sonra kod. `deploy_bridge.py` tum SQL'i (027 dahil) calistirir.

### Yavaslik taramasi (26 Aralik 2026) - 2 kucuk duzeltme kodda, TEST EDILMEDI
- Posni mektup listesi turetilmis listeleri onbellege aliyor; satir ici eski fotograf bir kez cozuluyor.
- [ ] flutter analyze + flutter test (`test/media_polish_test.dart`, `test/media_viewer_test.dart`).
- [ ] Rapordaki riskli bulgular (rozet akislari, ders notlari) onay bekliyor.

### ACIL: hesap silme ortak alani siliyordu (26 Aralik 2026) - kodda, TEST EDILMEDI
- `server/sql/027_purge_keeps_shared_spaces.sql`: baska uyesi olan ortak alan silinmez.
- [ ] server npm test; `server/test/purge-shared-space.sql` deneme veritabaninda.
- [ ] Onayla sunucuya uygula. Uygulamadaki "kisiyi sil" (severPair) ayni riski tasiyor, acik.

### Sohbet ust bari: iki acilir menu (26 Aralik 2026) - kodda, TEST EDILMEDI
- Sira: kalp dugmesi (menuden cikti), Aramalar menusu, uc nokta menusu.
- [ ] flutter analyze + flutter test (`test/chat_features_test.dart`, `test/conversation_style_test.dart`).
- [ ] Telefonda birebir ve Posni sohbetinde dene. Sunucu yayini gerekmiyor.

### "Birlikte N. gun" karti kaldirildi, gun sayaci ozel gun satirinda (26 Aralik 2026) - kodda, TEST EDILMEDI
- Baslangic tarihi secme ve togetherStart okuma/yazma kodu da silindi; kayitli veriler duruyor.
- [ ] flutter analyze + flutter test (`test/together_memory_test.dart`).
- [ ] Telefonda dene. Sunucu yayini / SQL gerekmiyor.

### Haber yan menusunde sabitleme (26 Aralik 2026) - kodda, TEST EDILMEDI
- [ ] flutter analyze + flutter test (`test/news_drawer_pin_test.dart`, `test/news_screen_test.dart`).
- [ ] Telefonda dene. Sunucu yayini / SQL gerekmiyor.

### Sabit mesaj + bir kez acilan fotograf (26 Aralik 2026) - kodda, TEST EDILMEDI
- [ ] server npm test, flutter analyze, flutter test (`test/pins_view_once_test.dart`).
- [ ] Yayin (onayli): once `server/sql/026_view_once.sql`, sonra `write_policy.mjs`, sonra APK.
- [ ] Iki telefonla deneme.

### Aklimdasin kalbi + "sira sende" bildirimi (26 Aralik 2026) - kodda, TEST EDILMEDI
- [ ] server npm test, free-wakeup-worker npm test, flutter analyze + flutter test, Kotlin derlemesi.
- [ ] Onayla yayin sirasi: Cloudflare Worker (heart/turn turleri), sonra sunucu, sonra APK. SQL gerekmiyor.
- [ ] Iki telefonda dene (Ayarlar > bildirimler: "Aklimdasin" ve "Gunun Sorusu" acik olmali).

### Sayac karti, ani defteri, tema silme onayi, sabitleme (26 Aralik 2026) - kodda, TEST EDILMEDI
- [ ] flutter analyze + flutter test (ozellikle together_memory_test.dart).
- [ ] Telefonda dene. Sunucu yayini / SQL gerekmiyor.

### Sohbet aramasi, OSM harita, tek bildirim yazisi (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Konum bildirimi icin tek ayar: "Bildirim yazisi" (eski anahtarlar korunuyor).
- [x] Sohbet ici arama (sayac, oklar, vurgu, eski mesajlara atlama).
- [x] Paylasilan konum uygulama icinde OpenStreetMap haritasinda (internet yoksa eski harita).
- [ ] `flutter analyze`, `flutter test`, telefonda deneme.

### Ozel tema ve ozel gun/not duzenleme (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Ozel tema penceresine "Sifirla" ve balon/arka plan renkleri icin kod kutusu.
- [x] Ozel gun ve notlar duzenlenebiliyor (sunucu/kural degisikligi gerekmiyor).
- [ ] `flutter analyze`, `flutter test`, telefonda deneme.

### Kullanici adi degistirme (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Profil sayfasinda kullanici adi degisir; eski ad ayni islemde birakilir (`write_policy.mjs`).
- [ ] Test: flutter analyze/test, server npm test; telefonda deneme.
- [ ] Onayla: ONCE sunucu (write_policy; `sql/025_login_reads.sql` uygulanmadiysa o da), sonra APK.

### Hesap izni, e-posta degistirme, acilir menuler (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] 021'in dusurdugu kullanici adi/e-posta okuma izni geri eklendi (`sql/025_login_reads.sql`).
- [x] Profilde ad/e-posta gorunur; e-posta Sifre ve giris ekranindan degisir.
- [x] Menuler dugmenin ustunde acilir (`core/widgets/above_menu.dart`).
- [ ] Test: flutter analyze/test, server npm test; sql/025 deneme veritabaninda; telefonda deneme.
- [ ] Onayla: ONCE sunucu (`sql/025_login_reads.sql` + write_policy), sonra APK.

### Konum, canli konum, + menusu, indirme izni (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Konum alma duzeltildi; Google Haritalar'da acilir; canli konum.
- [x] Canli konum arka planda da guncellenir (Android konum on plan servisi; bildirim yazisi ayarlanabilir).
- [ ] Play'e cikilacaksa: on plan servisi (konum) beyani.
- [x] Sesli mesaj ve konum + menusunde; gonderen indirme iznini sonradan degistirir.
- [ ] Test: flutter analyze/test, server npm test, rules; telefonda konum denemesi.
- [ ] Onayla: once sunucu (`sql/024_live_location.sql` + write_policy) ve firestore.rules, sonra APK.

### Yonetim: sureli/kalici ban, fotograf gizleme, gruplar, Yetkilendir (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] 1 saat / 24 saat / 7 gun / kalici ban; asil yonetici banini gorevli degistiremez.
- [x] Fotograf gizleme, grup timeout ve gruptan cikarma, 6 yetki, kisi ayrintisinda Yetkilendir.
- [x] Sikayet sebepleri genisletildi; sikayette son 80 mesaj (500 karakter) goruluyor.
- [ ] Test: sunucu, worker, rules, Flutter testleri + analyze; sql/023 bir deneme veritabaninda.
- [ ] Onayla: ONCE `server/sql/023_moderation.sql`, sonra sunucu + panel + Worker + rules, en son APK.
- [ ] Karar: giris kayitlari sekmesi (Girisler) eklenmedi.

### Ban: hesap acik, sebep gorunur, gizli alan kapali (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Hesap kapatilmaz; engel sunucu, firestore.rules ve Worker'da uygulanir. Kisi yalnizca
  kendi kaydini (`GET /account/ban`) ve hesap silmeyi kullanir.
- [ ] Test: sunucu, worker, rules, Flutter testleri + analyze.
- [ ] Onayla: once sunucu + Worker + firestore.rules deploy, sonra yeni APK.

### Ban sebebi ve yonetici erisimi (26 Aralik 2026) - kodda, TEST EDILMEDI
- [x] Worker depolama ucu yalnizca `NEURAL_ADMIN_UID` hesabina acik; degisken yoksa kapali.
- [ ] Test: sunucu, worker ve Flutter testleri + analyze.
- [ ] Onayla: Worker ayarina `NEURAL_ADMIN_UID`, sunucu + panel + Worker deploy, yeni APK.
- [ ] Karar: web paneli sifreyle korunuyor, UID denetimi yok.

### Play kopyasindan tasinan ozellikler (25 Aralik 2026) - kodda (Flutter 333/333, sunucu 98/98, worker 19/19)
- [x] Sureli gecici sifre (000000 kalkti), hesap silme, sikayet/ban (panel dahil), yonetici ayrimi,
  sunucudan haber, TURN kodu. Paket adi, uygulama ici guncelleme ve izinler degismedi.
- [ ] Onayla: canliya alma (once yedek, sunucu env `NEURAL_ADMIN_UID`, sunucu + panel + kurallar, yeni APK).
  Eski uygulamada gecici sifreden yeni sifreye gecis calismaz.
- [x] Secilen tasarimlar, yazisiz tikler (okununca mavi), gazete tarzi haber, sunucuda RSS haber
  (TRT Haber, Evrim Agaci, Arkeofili), mesaj sirasi indeksi (018). Flutter 333/333, sunucu 103/103.
- [x] Ucuncu tur secimleri: H-A ust bar + H-B liste, D-B detay, Y-B yorum, S-B, O-C. Haberlerde
  "Yazilim" agirlikli 10 kaynak (~138 haber). Flutter 334/334, sunucu 104/104.
- [x] Yazili izin isteyen TRT Haber, Webrazzi, LOG cikarildi. Kalan 7 kaynakta izin kesin degil.
- [x] Haber aramasi eklendi (baslik ve ozet; Flutter 335/335).
- [x] Bulmaca kosesi: eklenmeyecek (karar).
- [x] Arama: telefon saati geriyse bildirime basinca arama ekraninin kapanmasi ve eski cihaz kayitlari
  duzeltildi (sunucu 104/104; Kotlin derlendi). Yayin ve telefon denemesi bekliyor.
- [ ] TURN: Cloudflare'de acilacak (kart kullanicida); sunucuya TURN_KEY_ID, TURN_KEY_API_TOKEN,
  CLOUDFLARE_ACCOUNT_ID, CLOUDFLARE_ANALYTICS_TOKEN. Yonetici depolama kartinda aylik kullanim hazir.
- [x] Sunucu yedegi alindi (pre-deploy-20261225T210736Z). Anahtar girisi: tools/server/set_cloudflare_keys.py
  (kullanici calistirir).
- [x] 26 Aralik: Oracle sunucusu yayinlandi (onayli). health 200, news 103, nginx ayari depoyla esitlendi.
  Panel, worker, firestore.rules ve APK gitmedi. Telefonda deneme bekliyor.
- [x] 26 Aralik: 1.18.11+2142 APK derlendi (artifacts/releases/1.18.11, imza dogrulandi). Yayinlanmadi, telefonda deneme bekliyor.
- [x] 26 Aralik: 1.18.11+2142 herkese yayinlandi (commit edc9399, GitHub release, sunucu, guncelleme
  bildirimi). Telefonda deneme bekliyor. Not: enmiraakilinc/News deposu HERKESE ACIK.
- [x] PIN tuzlu ozet olarak saklaniyor, allowBackup=false (Flutter 334/334). Sifre sifirlama siniri
  zaten X-Real-IP kullaniyor.
- [ ] General Mobile: mesaj bildirimi ayari, izin, pil kisitlamasi kontrolu. Huawei (GMS yok): HMS gerekir.
- [ ] Telefonda deneme.

### Sohbet hizi ve canli akis (13 Aralik 2026) - kodda (Flutter 328/328, analiz temiz, sunucu 89/89)
- [x] "Profil bilgisi alinamadi" (melekim): ad hesaba ozel yerelde tutuluyor
  (`chat_profile_name_<uid>`), oturum gec gelse de son ad gosteriliyor; ag hatasinda 2/5/10 sn
  sessiz yeniden deneme (`contacts_screen.dart`).
- [x] Sunucu: `watch` icinde tanimsiz `request` duzeltildi, tick hatalari sureci cokertmiyor
  (`server/src/main.mjs`, test `server/test/watch-tick.test.mjs`).
- [x] Ayni canli sorgular telefonda tek SSE akisini paylasiyor (`oracle_primary_store.dart`, test eklendi).
- [x] Mesaj/sohbet listesi akis yeniden baglanirken guncellemeleri ve bekleyen mesajlari gizlemiyor
  (`chat_service.dart` `_liveOrLocal`); akis kopukken 10 sn'de bir yedek okuma; one gelince
  gonderim kuyrugu hemen calisiyor.
- [x] Gelen arama saat toleransi -5 sn -> -60 sn (`VoiceCallSupport.kt`). Kotlin derlemesi APK ile dogrulanacak.
- [x] Commit/push yapildi (onayli, 13 Aralik 2026): `e0cfe69`, `origin main`.
- [x] APK derlendi (onayli, 13 Aralik 2026): 1.18.10+2141, `artifacts/releases/1.18.10/`, 47104088 bayt,
  SHA-256 5143ed38...c91bfbba, imza sertifikasi dogrulandi (c9419e64...), arm64 + x86_64.
  `pubspec.yaml` surum degisikligi henuz commit edilmedi. Telefonda denenmedi.
- [x] Sunucu deploy (onayli, 13 Aralik 2026 01:42): `tools/server/deploy_watch_tick_fix.py`, yalnizca
  `server/src/main.mjs`; once sunucudaki dosyanin `ba587d8` ile ayni oldugu dogrulandi. Yedek:
  `/var/lib/neural-backups/watch-tick-fix-before-20261213014219`. neural-api ayakta, genel adres cevap veriyor.
- [x] Commit/push (onayli, 13 Aralik 2026): surum (`pubspec.yaml`), deploy betigi, CLAUDE.md, YAPILACAKLAR; `origin main`.
- [x] GitHub release `v1.18.10` acildi (onayli, 13 Aralik 2026): hedef `4fc6250`, universal + arm64 APK
  (47104088 bayt, SHA-256 5143ed38...c91bfbba, GitHub ozetiyle ayni), "Latest". Notlar
  `docs/releases/NEXT_PUBLIC_NOTES.txt` ("Build code: 2141").
- [x] Uygulama ici guncelleme kaydi ve bildirimi (onayli, 13 Aralik 2026): `stage_vps.py --version 1.18.10`
  (aktarilan APK ozeti ayni) ve `publish_primary.py --version 1.18.10`. 19 uyenin guncelleme erisimi
  korundu, bildirim gonderildi, birincil mod degismedi. Yedek: `private/backups/primary-release-before-1.18.10.json`.
- [x] Commit/push (onayli, 13 Aralik 2026): surum notlari ve YAPILACAKLAR kaydi, `origin main`.
- [ ] Telefonda deneme: mesaj gonder/al geri-ileri yapmadan, profil satiri, arama zili (on/arka plan).
- [ ] Sunucu journal'inda cokme kaydi salt-okunur kontrol (SSH izni gerekiyor).

### 1.18.9+2140 - yayinlandi (Flutter 327/327, analiz temiz, Kotlin OK, sunucu 88/88)
- [x] APK derlendi (onayli, 7 Aralik 2026): `artifacts/releases/1.18.9/`, 47096251 bayt,
  SHA-256 ba80f1e6...dc2f9b745, imza sertifikasi dogrulandi (c9419e64...), versionCode 2140,
  arm64 + x86_64. arm64 dosyasi universal ile ayni. Telefonda henuz denenmedi.
- [x] Commit/push yapildi (onayli, 7 Aralik 2026): `08ca0a5`, `origin main`; APK'lar commit'e
  girmedi.
- [x] Sunucu + panel deploy yapildi (onayli, 7 Aralik 2026; ayrinti: "Web panel sifre sifirlama").
- [x] Deploy kaydi ve betigi commit/push (onayli): `c175631`, `origin main`.
- [x] GitHub release `v1.18.9` acildi (onayli, 7 Aralik 2026): hedef `c175631`, universal + arm64
  APK (47096251 bayt, SHA-256 ba80f1e6...dc2f9b745, GitHub ozetiyle ayni), notlar
  `docs/releases/NEXT_PUBLIC_NOTES.txt` ("Build code: 2140").
- [x] Uygulama ici guncelleme kaydi ve bildirimi (onayli, 7 Aralik 2026): `stage_vps.py --version
  1.18.9` (sunucuya aktarilan APK ozeti ayni) ve `publish_primary.py --version 1.18.9`. Firestore ve
  Postgres `config/private_app_version` = 1.18.9 / 2140 (SHA-256 ba80f1e6...), sunucuda
  `active.json` = 1.18.9 (rollback yok), 19 uyenin guncelleme erisimi korundu, guncelleme
  bildirimi gonderildi. GitHub `v1.18.9` "latest". `neural-api` active. Yedek:
  `private/backups/primary-release-before-1.18.9.json`. 1.18.8 icin ayri kayit/bildirim yapilmadi;
  1.18.9 onun yerine gecti.
"Uygulamaya gec" uygulamayi acmiyor (yeni istek):
- [x] Kok sebep: uygulama ici tarayici (WebView) `intent://...;scheme=neuralscope` baglantisini
  disari veremeyince yedek sayfayi (`#uygulama-acilamadi`) kendi icinde aciyordu: "Uygulama
  acilamadi". Sunucudaki panel dosyalari depoyla ayni, sorun uygulamadaydi.
- [x] Duzeltme: tarayici kendi uygulama baglantimizi (`neuralscope://` veya bizim paketi hedefleyen
  `intent://`) taniyor, tarayiciyi kapatip uygulamaya donuyor. Diger `intent://` baglantilari once
  hedef uygulamada aciliyor, olmazsa yedek adrese gidiyor (javascript/file/content/data reddedilir).
Temalar (yeni istek):
- [x] Turuncu: canli ama goz yormayan ton (#D46F11 vurgu, koyu turuncu balon, okunur kontrast).
- [x] Ask: Ay isigi duzeninde (siyah zemin), mor yerine koyu soylu kan kirmizisi (balon #7A0C17).
- [x] Yazi kurali: karanlik temalarda tum yazilar beyaz, aydinlikta siyah; balon rengi gerekirse
  yaziyla en az 4.5 kontrast olacak sekilde ayarlanir. Gonder okunun rengi yaziyla ayni.
- [x] Ozel temalar adla kaydediliyor (en fazla 20), tema menusunde Aydinlik / Karanlik basligi
  altinda gorunuyor; kalemle duzenlenir veya silinir. Eski tek "ozel renk" secimi kaybolmaz,
  "Ozel renk" adli kayitli temaya donusturulur.
- [x] Renk secimi: hex kodu alani + gorsel secici (renk, doygunluk, parlaklik kaydiraclari);
  ikisi birbirini gunceller. Karanlik / Aydinlik secimiyle birlikte calisir.
Web panel sifre sifirlama (yeni istek):
- [x] "Reddet" (acik istekler icin) ve "Sil" (tum istekler) butonlari; ikisi de onay soruyor.
  Not: panelde daha once yalnizca "Onayla" vardi, "Reddet" de eklendi. Sunucuda iki yeni uc:
  `/admin/api/password-reset-reject`, `/admin/api/password-reset-delete`.
- [x] Sunucuya ve panele yuklendi (onayli, 7 Aralik 2026 22:42, `tools/server/
  deploy_password_reset_actions.py`). Once veritabani yedegi (`neural-haber-20261207T194236Z.dump`)
  ve eski dosya yedegi (`/var/lib/neural-backups/password-reset-actions-before-20261207224245`).
  Sunucudaki eski dosyalar depodaki onceki surumle (`dcfb7d4`) birebir ayniydi. Dogrulama: uc
  dosyanin ozeti depoyla ayni, `neural-api` active, yeniden baslama 0, `/v1/capabilities` 200 (ic
  ve dis), yeni uclar oturumsuz istege 401 (var ve korumali), kayitlarda hata yok.
Haber yan menusu ve aramalar (yeni istek):
- [x] Menu tam acikken sol ustte geri oku; basinca menu kapanir (kaydirarak kapatma da duruyor).
- [x] Cevapsiz arama sohbete yazma duzeltildi. Kok sebep: yalnizca caldirma suresi dolunca
  yaziliyordu; arayan acilmadan kapatinca (en sik durum) hic yazilmiyordu. Kisi ayrintilarindaki
  sabit aciklama satiri gercek bir anahtar oldu: "Cevapsiz aramalari sohbete yaz" (kisiye ozel,
  varsayilan acik). Yalnizca cevapsiz aramalar yazilir (reddedilen / yanitlanan yazilmaz).
- [x] "Sesli Notlarim" menu maddesi kaldirildi (onayli). Kayitlar silinmedi; sesli notlar
  "Kendime Notlar" icinde duruyor.
- [x] "Son kapanma nedenleri" silinmedi, yalnizca Ayarlar menusunden gizlendi (karar). Telefon
  denemelerinde: Ayarlar ekraninin basligina ("Ayarlar") uzun basinca acilir. Tani kanali, hata
  kaydi ve testler korundu.
- [x] Cagri gecmisi degerlendirmesi: eklenmedi (karar onerisi). Sohbetteki arama mesajlari zaten
  hafif bir gecmis gorevi goruyor; ayri gecmis yeni tablo/koleksiyon, her aramada ek yazma,
  okuma kurali ve ekran demek.
Ders notlari (yeni istek):
- [x] Gorselli notta "Galeriye kaydet" butonu (telefon galerisine).
- [x] Belgeli notta "Belgeyi indir": kaydetme yeri secilir (varsayilan Indirilenler). Ortak
  notlarda 1 haftalik sure dolduysa pasif.
- [x] Baglanti iceren notta "Baglantiyi kopyala" (notun tamamini kopyalayan "Kopyala" da duruyor).
Sohbete video yukleme hizi (yeni istek):
- [x] Olcum (sunucuda salt-okunur): 7 Aralik'taki 62.8 MB'lik video 143 parca, 18 istek, ~38 sn
  (istek basina ~2.1 sn). Fotograflarda 4 ayri sira bekleyen istek (ek kaydi, onizleme, parcalar,
  "hazir") yuzunden yavas agda 6-17 sn.
- [x] Darbogazlar: (1) video sikistirilmadan gidiyor (en buyuk etken); (2) parcalar JSON icinde
  base64 gidiyor, %33 fazla veri; (3) istekler tek tek: biri bitmeden digeri baslamiyor, arada
  sunucu isleme ve cevap suresi bosa gidiyor; (4) her parca grubu once telefona diske yazilip
  (`outbox`) sonra gonderiliyordu: 63 MB video icin ~84 MB gereksiz disk yazimi. Zaman asimi
  (120 sn/istek) ve sunucu siniri (8 MB/istek, nginx 110 MB) sorun degil.
- [x] Yapilan (yalnizca uygulama, sunucu degismedi): ayni anda iki parca grubu yolda (biri
  sunucuda islenirken digeri yuklenir; yazi mesajlari icin ayri yol bos kalir); grup basina 10
  parca (8 yerine, istek sayisi ~%20 az); sohbet eki parcalari diske yazilmadan bellekten
  gidiyor (yarim kalan yuklemeler zaten tamamlanmis sayilmadigi icin kalicilik ise yaramiyordu).
  Veri miktari degismedi.
- 720p sikistirma ve base64'suz (ikili) yukleme: karar geregi beklemede ("Bekletilen").

### 1.18.8 (APK, commit/push, sunucu kurali, GitHub release yapildi; uygulama ici guncelleme 1.18.9 ile yapildi)
Son kullanilanlarda tek kart (yeni istek):
- [x] Kok sebep: web paneldeki "Uygulamaya gec" (`neuralscope://open`) tarayicidan acilinca
  MainActivity (singleTop) tarayicinin gorevi icinde ikinci bir kopya olarak basliyordu; son
  kullanilanlarda tarayici karti uygulamayi gosteriyor, kendi kartimiz da duruyordu.
- [x] Duzeltme: baglanti artik gorunmez ara ekrana (`DeepLinkActivity`) gelir; uygulamayi kendi
  kartinda one getirir (acik kopya kullanilir) ve hemen kapanir. Veri tasinmaz.
- [x] Ek koruma: kurulum/guncelleme ekranindaki "Ac" ile acildiktan sonra ana ekran simgesine
  basilinca olusabilen ikinci kopya kapanir, mevcut kopya one gelir.
- [x] Kontrol edildi, sorun yok: bildirim, arama ve mikrofon bildirimlerinden acilis (yeni gorev
  istegiyle mevcut karti buluyor); gelen arama ve uyandirma ekranlari son kullanilanlarda zaten
  gizli. `launchMode` / `taskAffinity` degistirilmedi (kamera / dosya secici gibi ekranlar
  kapanmasin diye).
Ders notlarina belge (yeni istek):
- [x] Ders notu ekranina "Belge ekle" dugmesi: PDF, Word (doc/docx), Excel (xls/xlsx), PowerPoint
  (ppt/pptx), OpenDocument, RTF, TXT, CSV; en fazla 100 MB. Sayfada "Belge" basligi ve dosya adi.
- [x] Dokununca PDF uygulama icindeki PDF goruntuleyicide acilir (tarayicidaki ile ayni, ekran
  korumali, baska uygulamaya verilmez); diger turler telefondaki uygun uygulamayla acilir.
- [x] Saklama: kisisel ders notlarinda belge kalici (telefonda + kisisel bulut yedegi). Ortak ders
  notlarinda video/ses gibi sifreli parcalar halinde ve 1 hafta (sunucu ortak ders dosyalarini 1
  hafta okutuyor). Silinince dosya da silinir.
Erken "goruldu" (yeni istek):
- [x] Mesaj yalnizca sohbet sayfasi en ustteyken, gizli degilken ve uygulama on plandayken okundu
  isaretlenir (`chatVisibleForReading`). Sohbetin ustunde tarayici, haber, profil gibi bir sayfa
  aciksa veya uygulama arka plandaysa gelen mesaj okunmamis kalir; sohbete donulunce isaretlenir.
  Sohbet ve mektup ekrani icin gecerli.
"Haberlere gonder" (yeni istek, HesapMakinesi'ndeki "hesap makinesine gonder" mantigi):
- [x] Kisi ayrintilarinda (yalnizca birebir sohbet) "Beni haberlere gonderebilir" anahtari: her
  kisi kendi iznini verir. Karsi taraf izin verdiyse "Haberlere gonder" butonu gorunur; izin yoksa
  gizli.
- [x] Basilinca karsi tarafin uygulamasi gizli alandaysa ustteki tum sayfalari kapatip haber
  sayfasina doner (geri tusuyla ayni). Arama suruyorsa arama bitince doner. Uygulama kapaliysa
  zaten haber sayfasinda acilir; eski bir istek yeni kurulumda kullaniciyi atmaz.
- [x] Izin ve istek sohbet kaydinda tutulur (`newsSendAllow`, `newsSend`). Sunucu kurali: herkes
  yalnizca kendi iznini yazar, istek yalnizca karsi uyeye ve o izin verdiyse gider; gruplarda yok.
  Yeni SQL / tablo gerekmedi.
- [x] Sunucuya yayinlandi (7 Aralik 2026 21:00, `tools/server/deploy_news_send_policy.py`): once
  veritabani yedegi (`neural-haber-20261207T175957Z.dump`) ve eski dosya yedegi
  (`/var/lib/neural-backups/news-send-policy-before-20261207210002`). Sunucudaki eski dosya depodaki
  onceki surumle birebir ayniydi. Dogrulama: dosya ozeti depoyla ayni, `neural-api` active,
  yeniden baslama 0, `/v1/capabilities` 200 (ic ve dis adres), kayitlarda hata yok.
Bildirim / titresim devamliligi (yeni istek):
- [x] Bulgu (kod): her mesaj ayni numarali (898), ayni metinli bildirimi guncelliyordu; Android
  icerigi degismeyen guncellemede yeniden ses/titresim vermeyebiliyor ("ilk 1-2 mesajdan sonra
  susuyor"). Artik eski bildirim kaldirilip sayili ("Yeni mesajin var. (3)") yeni bildirim
  gosteriliyor; uygulama acilinca bildirim kalkiyor ve sayac sifirlaniyor.
- [x] Bulgu (FCM): "Sadece titresim" modunda push hicbir bildirime donusmuyordu; FCM bu durumda
  sonraki yuksek oncelikli mesajlari dusuk oncelige indirebiliyor (telefon uykudayken dakikalarca
  gecikme). Artik titresimle birlikte sessiz, durum cubugunda simgesi olmayan, kilit ekraninda
  gorunmeyen ve 3 sn'de kendiliginden kalkan bir iz bildirimi birakiliyor.
- [x] Pil kisitlamasi: Ayarlar > Izinler'de "Pil kisitlamasi" satiri (HesapMakinesi'ndeki gibi);
  kaldirilirsa telefon uykudayken de bildirim gecikmez. Eskiden bu secenek hic yoktu.
- [x] Bulgu (sunucu, salt-okunur): son 30 saatte mesajlarin ~%80'i 10 sn icinde cihaza ulasmis,
  ~%10'u 10 sn - 2 dk, ~%10'u 2 dk'dan uzun (telefon uykusu / dusurulen oncelik). Son 24 saatte 26
  gonderim "http_410" (eski, gecersiz cihaz anahtari); en yeni anahtar once denendigi icin mesaji
  engellemiyor.
- [ ] Not: Android 15'teki "Bildirim bekleme suresi" (Notification cooldown) ayari aciksa art arda
  gelen bildirimlerin sesi/titresimi telefon tarafindan kisilir; uygulama bunu kapatamaz, telefon
  ayarlarindan kapatilmali.
Bildirim ve akicilik:
- [x] Uygulama acikken (hangi ekranda olursa olsun) sohbet bildirimi ve titresim yok; arka planda /
  kapaliyken var (`AppVisibility.kt`). Uygulama aciksa icerik ve haber bildirimi / titresimi de yok.
- [x] Mesaj bildirimi: 1.18.6 sirasi geri geldi, hata servisi durdurmuyor, ikon yedekli; neden
  gosterilmedigi logcat'e (`NeuralChatPush`) yaziliyor.
- [x] Yazarken kasma: "yaziyor" yazmasi artik mesaj listesini yeniden cizdirmiyor; yazi kutusu ile
  liste ayri katmanda. "Yaziyor" tazeleme 3 sn -> 5 sn.
- [x] "Ifade birak" hizli bari HesapMakinesi'ndeki gibi: varsayilan 6, en fazla 8, sonda kalem.
Medya gonderimi:
- [x] Fotograf / video onizlemesinde "Indirilebilir / Indirilemez" secimi; secim sohbette kalir.
- [x] Onizleme buyudu; dokununca fotograf tam ekran (iki parmakla buyutme), video tam ekran
  oynatici (buyutme, hiz). Videonun ilk karesi onizlemede gorunur.
- [x] Fotograflar gondermeden once kucultuluyor (kalite 85, uzun kenar ~2560 px, konum bilgisi
  atilir); kuculmezse orijinal gider, GIF'e dokunulmaz. Eskiden 3-12 MB orijinal gidiyordu.
Goruntulu arama:
- [x] Arka plan bulaniklastirma calismiyordu: kamera karesi yan geldigi halde kisi algilayiciya
  dondurulmeden veriliyordu (kisi bulunamiyordu); her karede agir RGB donusumu takilma yapiyordu.
  Kare dik cevrilerek veriliyor, birlestirme YUV'de ve hafif.
- [x] Yildiza dokun = bulanik ac/kapat (acikken sari), basili tut = beyaz / gorsel secenekleri.
  Alt menude de "Bulanik arka plan" ve "Arka plan sec" var.
- [x] Baglaninca WhatsApp duzeni: ust cubuk kalkar, karsi taraf tam ekran, kendi goruntun kucuk
  pencerede (surukle; dokununca yer degistirir). Kontroller altta ince tutamakla acilan panelde
  (Aramayi bitir dahil). Baglanti oncesi ekran ayni.
- [x] Video veri siniri: giden video en fazla 600 kbit/sn, 15 kare (eskiden sinirsizdi, 1.5-2.5
  Mbit'e cikabiliyordu). Giden video saatte en fazla ~270 MB (eskiden ~700-1100 MB olabiliyordu).
Temalar:
- [x] Tema listesi sadelesti: Karanlik, Acik (Aydinlik), Mor, Seftali, Nane kaldirildi. Aydinlik tema
  yalnizca Leylak. Karanlik (siyah zeminli): Pastel mavi, Gece mavisi, Ay isigi, Pudra, Love, Turuncu.
  Secim ekraninda "Aydinlik Temalar" ve "Karanlik Temalar" basliklari; Ozel renk en altta.
- [x] Kaldirilan temayi kullananlar otomatik tasinir: Karanlik -> Gece mavisi, Mor -> Ay isigi,
  Acik / Seftali / Nane -> Leylak (sohbet ve haber ekrani). Haber ekraninin varsayilani Gece mavisi.
- [x] Love: koyu bordo #2B0608 zemin, kizil balon, acik yazilar. Turuncu: ana renk #D46F11, balon ayni
  tonun koyusu (#8A4507, beyaz yazi).
- [x] Ozel renk: hazir oneriler kaldirildi; yalnizca hex kodu + Karanlik / Aydinlik secimi. Gecersiz
  kodda Uygula kapali.
- [x] "✓✓ Okundu": her temada balona gore en az 4.5 kontrastli mavi (once WhatsApp mavisi).
Temizlik:
- [x] `lib/features/tools/recipe_screen.dart` silindi (onayli; hicbir yerden kullanilmiyordu).
Dogrulama:
- [ ] Telefonda: bulaniklastirma kisiyi net, arkayi bulanik gosteriyor mu; kamera takiliyor mu;
  tutamak, panel, kucuk pencere yer degistirme; aramada goruntu netligi.
- [ ] Telefonda: onizleme secimi ve buyutme; fotograf kalitesi yeterli mi.
- [ ] Telefonda: tema basliklari, Leylak, siyah zeminli temalar, Love bordo, Turuncu #D46F11, ozel renk
  Karanlik/Aydinlik, eski temasi kaldirilan hesapta otomatik gecis;
  "Okundu" her temada belirgin mi.
- [ ] Telefonda: hizli bar tek satirda, duzenleme kaydediliyor.
- [ ] Telefonda: web panelden "Uygulamaya gec", bildirimden acma, guncelleme sonrasi "Ac" + simge;
  son kullanilanlarda tek kart kaliyor mu.
- [ ] Telefonda: ders notuna PDF ve Word ekle, listede gorunuyor, PDF uygulama icinde aciliyor,
  Word telefondaki uygulamayla aciliyor; ortak derste karsi taraf da acabiliyor.
- [ ] Telefonda: tarayici / haber / profil acikken gelen mesaj karsi tarafta "Okundu" olmuyor;
  sohbete donunce oluyor. Uygulama arka plandayken de okunmamis kaliyor.
- [ ] Telefonda (sunucu kurali yayinlandiktan sonra): "Beni haberlere gonderebilir" anahtari,
  karsi tarafta butonun gorunmesi / gizlenmesi, basinca karsi tarafin haber sayfasina donmesi.
- [ ] Telefonda: arka planda / kapaliyken art arda 5 mesaj -> her birinde titresim ve bildirim
  sayisi artiyor; "Sadece titresim" acikken her mesajda titriyor; pil kisitlamasi kaldirilinca
  uyku modunda 5-10 sn icinde geliyor.
- [ ] Telefonda: uygulama acikken mesaj gelince titresim/bildirim yok; arka planda / kapaliyken
  bildirim geliyor; yazarken akicilik. Bildirim yine gelmezse: Mesaj bildirimi acik mi, "Sadece
  titresim" kapali mi, Android bildirim izni var mi (her surumde ayarlar sifirlanmis olabilir).

### Bekletilen (karar: simdilik yapilmayacak)
- [ ] Ortak ders notlarindaki belgeler kalici olmayacak (karar, 7 Aralik 2026): mevcut okuma
  kurali korunur, 1 hafta saklanir; sunucu SQL kurali simdilik degistirilmez.
- [ ] Ses kaydinda indirilebilir / indirilemez: ses kayitlari alicida hic indirilemiyor; alicida
  indirme + sunucu kurali degisikligi (sunucu deploy onayi) gerekir.
- [ ] Videolari gondermeden once 720p'ye sikistirma (karar, 7 Aralik 2026: simdilik beklemede).
  Projede `media3-transformer` zaten var; tipik videoda boyut 3-5 kat kuculur.
- [ ] Video/ek parcalarini base64 olmadan (ikili) gonderme (karar, 7 Aralik 2026: simdilik
  beklemede). Veri ~%25 azalir; sunucu degisikligi ve deploy onayi gerekir.

### Telefonda denenecek (1.18.7'den kalan, 1.18.8 ile birlikte)
- [ ] Uygulama normal aciliyor ve calisiyor (sunucuda girise engel kontrolu eklendi; deploy sonrasi
  henuz uygulamadan istek gelmedi).
- [ ] Mesaj ekrani: klavye acma/kapama ve mesaj gonderme akici mi (telefonsuz olculemedi).
- [ ] Mesaj bildirimi gelis suresi ve 1 saatlik omur (1.18.8 ile birlikte denenecek).
- [ ] Simge (ana ekran, uygulama cekmecesi, temali simge) ve bildirim cubugundaki ikon (mesaj, arama).
- [ ] Uygulama kapaliyken "Sadece titresim" acik, karsidan mesaj -> titremeli.
- [ ] Web panel (telefondan): her acilista sifre, sifre degistirme, engelle / engeli kaldir,
  engellenen hesapla uygulamaya girilemiyor, "Uygulamaya gec" uygulamayi aciyor.
- [ ] Onceki surumlerden kalan denemeler: sayac, PIN degistirme, gizli kelime, aramalar, uyandirma,
  bildirim anahtarlari, alt menu ustunde kalan yazilar; 1703 + "Yorum yap" (beyaz yanip sonme yok,
  bir sure gizli alanda kaldiktan sonra da); gizli kasa hizi; ucak modunda son 200 mesaj ve ekler
  (foto, video, belge, sesli mesaj); indirilebilir/indirilemez gonderim, indirme izni, "Sinirsiz"
  sure, 100 MB'a yakin video, ders notlari. Sorun olursa "Son kapanma nedenleri" kayitlari
  bildirilecek (Ayarlar basligina uzun basinca acilir).
- [ ] 1.18.9: video yukleme suresi (onceki ~38 sn / 63 MB ile karsilastir), yukleme sirasinda
  yazi mesaji gidiyor mu, yukleme yarida kesilince sohbet bozulmuyor mu.

### Karar bekleyen
- [ ] Mesaj disi icerikler (mektup vb.) arka planda titremiyor: `app/morse` kanali yalnizca acik
  uygulamada kayitli. Cozum: kanali tum Flutter motorlarina kaydeden kucuk yerel eklenti.
- [ ] HesapMakinesi gibi `notification` yuklu push (daha hizli). Simdilik uygulanmayacak (karar);
  yapilirsa "sohbet aciksa gosterme", "sadece titresim" ve mesaj bildirimi anahtari once sunucuya
  tasinmali.
- [ ] Gizli alan uygulama yeniden acildiginda bir sure (ornek 10 dakika) acik kalsin mi? Su an her
  yeniden baslangicta PIN isteniyor.
- [ ] Bildirim ayarlarinda gizli resimler / ortak dilekler / ozel gunler bildirimlerinin silinmesi
  (silme kurali geregi onay gerekli).

### Bakim (onayla yapilir)
- [ ] Sunucu yedekleri: `/var/backups/neural-predeploy-20261206210453.tgz` (eski push anahtarini
  iceriyor), `/var/lib/neural-backups/admin-panel-bans-before-20261207182032`,
  `/var/lib/neural-backups/news-send-policy-before-20261207210002`,
  `/var/lib/neural-backups/password-reset-actions-before-20261207224245`. Yeni surum sorunsuz
  calisinca silinebilir.
- [ ] Sunucuda `/opt/neural/server/src` icinde eski `.bak` / `.backup` dosyalari birikmis.
- [ ] Sunucudaki kullanilmayan `src/admin.mjs` ve veritabanindaki eski `admin_apply('ban')` /
  `admin_banned()` fonksiyonlari: karar geregi simdilik birakildi.
- [ ] Yayin araclari (`tools/releases/build.ps1`, `publish.py`) Windows'a gore yazili; Linux'ta
  ayni adimlar elle yapiliyor. Istenirse Linux surumu yazilabilir. Not: Linux'ta Gradle icin
  `JAVA_HOME=/usr/lib/jvm/java-21-openjdk` gerekli (varsayilan JDK 27 calismiyor).
- [ ] `tools/telegram-cloud-bot`: Telegram ve PC ajani baglantisi buradan dogrulanamadi.
- [ ] Cloudflare (wrangler) oturumunda `billing:write` izni eksik uyarisi; is engellemiyor.

## Gecmis (tamamlanan isler)

## Sunucu depolamasi azaltildi (12 Aralik 2026, onayli)

- [x] Disk 30 GB (boot volume 47 GB; 200 GB ucretsiz kota, buyutme simdilik yapilmayacak).
  Kalici kazanc ~1.5 GB: 21 eski APK silindi (1.18.9 ve 1.18.7 kaldi), `VACUUM FULL
  neural.documents` 687 MB -> 76 MB (once yedek alindi, sonra istekle silindi). Son durum
  13 GB / %45, `neural-api` active.
- [x] `dnf clean all` kalici olmadi (`dnf-makecache.timer` yeniden indiriyor); gunlukler 100 MB'a
  indirildi. Zamanlayiciya, Ekim goc yedegine (`/home/opc/.local/share/neural-backups`, 487 MB),
  DB yedek suresine ve kalici kod onlemine dokunulmadi (kullanici karari: etkisi yalnizca yuzde).
  Yarim kalan yerel indirme durduruldu ve silindi.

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

## 1.18.7+2138 - kodda (Flutter 292/292, analiz temiz, sunucu 86/86, Worker 19/19)

Worker ve sunucu deploy edildi (7 Aralik 18:20). Kod commit edilip `origin main` dalina gonderildi.
APK, GitHub release ve sunucu yayini yapilmadi; ayri onay bekliyor.

### Commit/push (7 Aralik 2026) - yapildi
- [x] Surum `1.18.6+2137` -> `1.18.7+2138` (`pubspec.yaml`).
- [x] Kullaniciya gosterilecek notlar `docs/releases/NEXT_PUBLIC_NOTES.txt` icinde (yayin araci
  GitHub ve uygulama guncelleme ekraninda bu metni kullanir). Admin panel degisiklikleri yalnizca
  yoneticiyi ilgilendirdigi icin genel notlara yazilmadi.
- [x] Commit'e onceki oturumdaki simge, bildirim ikonu, titresim ve bildirim hizi isleri de girdi
  (daha once commit edilmemislerdi).

### Yayin (7 Aralik 2026) - yapildi ve dogrulandi
- [x] `stage_vps.py --version 1.18.7`: APK `/var/lib/neural/releases/1.18.7.apk`, aktarim ve sunucudaki
  SHA-256 `1b7ce372f14b069d62de2ffd47f4afc777212c08dd4bba728ca34d8a7242f285` ile ayni.
- [x] `publish_primary.py --version 1.18.7`: GitHub release `v1.18.7`
  (https://github.com/enmiraakilinc/News/releases/tag/v1.18.7, commit `2face6c`, taslak degil,
  "latest"); `Neural-Haber-1.18.7-arm64.apk` ve `-universal.apk` (GitHub ozeti ayni SHA-256),
  aciklamada surum notlari ve `Build code: 2138`.
- [x] Guncelleme kaydi: Firestore ve Postgres `config/private_app_version` = 1.18.7 / 2138, sunucuda
  `active.json` = 1.18.7 (rollback yok), 19 uyenin guncelleme erisimi korundu; guncelleme
  bildirimi gonderildi. `neural-api` active. Yedek: `private/backups/primary-release-before-1.18.7.json`.

### APK (7 Aralik 2026) - derlendi
- [x] Once tum testler: Flutter 292/292 (analiz temiz), sunucu 86/86, Worker 19/19.
- [x] Commit `db94109` kodundan, JDK 21 ile, `build.ps1` tarifiyle ayni ayarlar: arm64-v8a + x86_64,
  `NEURAL_POSTGRES_READS=true`, `NEURAL_POSTGRES_PRIMARY=true`, `NEURAL_PUBLIC_URL=https://158.180.38.94`.
- [x] Kontroller: versionName 1.18.7 / versionCode 2138, debug kapali, imza sertifikasi
  `c9419e64...d08c` ile ayni, manifestte `neuralscope://open`.
- [x] `artifacts/releases/1.18.7/`: `Neural-Haber-1.18.7-universal.apk` ve ayni dosya
  `Neural-Haber-1.18.7-arm64.apk` (46.96 MB), SHA-256
  `1b7ce372f14b069d62de2ffd47f4afc777212c08dd4bba728ca34d8a7242f285`, `build-report.json`.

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

### Uygulamaya gec butonu
- [x] Bulgu: sunucuda herkese acik tek web sayfasi admin paneli; ayri bir "web menusu" sayfasi yok.
  Buton admin paneline eklendi (`admin-panel/app-link.js`, tekrar kullanilabilir).
- [x] Android: `neuralscope://open` baglantisi eklendi (AndroidManifest, uygulamayi yalnizca acar,
  veri tasimaz; Flutter'a rota iletilmez). Chrome'da `intent://` adresi kullanilir; uygulama yoksa
  sayfa "Uygulama acilamadi ... Son surum" bilgisini gosterir. Masaustu/iPhone'da acma denenmez,
  aciklama gosterilir. Bos ekranda kalinmaz.
- [x] Manifest birlestirme JDK 21 ile dogrulandi. Not: sistemdeki varsayilan JDK 27 ile Gradle
  calismiyor ("27.0.1.1" hatasi); APK icin `JAVA_HOME=/usr/lib/jvm/java-21-openjdk` kullanilmali.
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

### Mesaj ekraninda klavye ve gonderme akiciligi
- [x] Klavye animasyonunda her karede butun yazma kutusu yeniden kuruluyordu; artik yalnizca
  klavye boslugunu veren kucuk parca kuruluyor (satir siniri yalnizca klavye acilip kapaninca degisir).
- [x] Gonderirken yanit yokken bile butun sohbet ekrani yeniden kuruluyordu; kaldirildi.
  Basarili gonderimde 3 yerine 1 yeniden kurulum.
- [x] Mesaj listesi: fotograf listesi, mesaj haritasi ve "okunmamis" cizgisi yalnizca yeni mesaj
  listesi gelince hesaplanir; okunmus/kendi mesajlar icin her cizimde okundu kaydi denenmez.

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
- [x] "Sadece titresim" calismiyor (kok sebep): titresim kullanim turu belirtilmeden caliniyordu.
  Android, arka plandaki uygulamanin (mesaj push'u gelince calisan servis) boyle titresimini
  sessizce yok sayar. Uygulama aciksa titriyor, kapali/arka plandaysa titremiyordu.
  `MorseVibration.kt` artik "bildirim" turunde titresir (Android 13+ VibrationAttributes, eskilerde
  AudioAttributes). Telefonun bildirim titresimi ayarina ve Rahatsiz Etmeyin moduna uyar. Kotlin OK.

## Surum 1.18.6+2137 (2026-12-07)

- [x] Sunucu deploy gerekmedi (sunucu degisikligi yok).
- [x] APK 1.18.6+2137 (46.7 MB, imza c9419e64..., sha256 0fa80d8d...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.6`, guncelleme kaydi ve bildirimi.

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
- Not (sunucu, salt okuma): son 3 saatte 8 kez `chat_notification_push_failed http_410` (eski/gecersiz
  bir bildirim kaydi). Sunucuda baska hata yok.

## Surum 1.18.5+2136 (2026-12-07)

- [x] Sunucu deploy gerekmedi (sunucu degisikligi yok).
- [x] APK 1.18.5+2136 (46.7 MB, imza c9419e64..., sha256 79939e1d...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.5`, guncelleme kaydi ve bildirimi.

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

## Gizli ekrandayken yorum sayfasina atilma - kodda (Flutter 276/276)

Belirti (telefon): gizli ekrandayken yorum yap sayfasi one geliyor; PIN yazip "Yorum yap" gitmiyor.
Telefon bagli degil; tam uygulama yapisiyla test edildi, tek yorum sayfasinda akis calisiyor.
- [x] Sebep (en olasi): haber kartina hizli iki dokunus iki yorum sayfasi aciyordu; PIN biriyle
  kapaninca digeri gizli ekranin ustunde kaliyordu. Duzeltme: kart bir yorum sayfasi acikken
  ikinciyi acmaz.
- [x] Guvence: gizli alan acikken ekranda kalan her yorum sayfasi kendini kapatir
  (`privateAreaOpen`); PIN ile gecis zaten tum haber sayfalarini kapatiyor (1.18.4).
- [x] Testler: cift dokunusta tek sayfa + PIN ile sayac; ustte kalan yorum sayfasinin kapanmasi.

## Surum 1.18.4+2135 (2026-12-07)

- [x] Sunucu deploy: SQL 015 (`neural.admin_list_accounts`), `admin_accounts.mjs`, `admin-panel/panel.js`.
  Yedek: `/var/backups/neural-predeploy-20261207-011620.tgz`. API rolu 8 hesap goruyor; servis `active`.
- [x] APK 1.18.4+2135 (46.7 MB, imza c9419e64..., sha256 44117ad3...), sunucuya aktarildi.
- [x] Commit, push, GitHub release `v1.18.4`, guncelleme kaydi ve bildirimi.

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
- [x] PIN penceresi yalnizca 4 rakam kabul ediyor (nokta/tire/harf yazilamaz, 4'ten fazlasi kesilir,
  eksik giriste uyari). Testli (`pin_change_test.dart`).

## Bildirim gizleme, 1703 cihaz akisi, panel sifre sifirlama - kodda (Flutter 267/267, sunucu 76/76)

- [x] 1. Gizli resimler / ortak dilekler / ozel gunler bildirimleri silinmedi: `kSuspendedContentNotifs`
  ile kapali (eskiden acik olsa da), ayar dugmeleri ve "Bildirim yazisi" kalem dugmeleri gizli.
  Listeden cikarilinca geri acilir. Kirmizi "+N" isaretleri ayni.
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

## Surum 1.18.3+2134 (2026-12-07)

- [x] Sunucu deploy: `services.mjs` ve `presence.mjs`. Yedek: `/var/backups/neural-predeploy-20261207-000058.tgz`.
  Servis `active`, `api_started`, ilk 3 dakikada hata yok.
- [x] APK 1.18.3+2134 derlendi (46.6 MB, imza c9419e64..., sha256 fac5e9e8...), sunucuya aktarildi.
- [x] Commit, GitHub push, release `v1.18.3`, guncelleme kaydi ve bildirimi (sonuc asagidaki ozette).

## Telefon testi sonrasi (1.18.2) - kodda duzeltildi, telefonda denenecek

Durum: duzeltmeler kodda, testler geciyor. Yeni APK ve deploy henuz yapilmadi.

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

- [x] 26.12: Sunucu yayinlandi (kod + 001-024 SQL). Yedek: pre-deploy-20261225T224251Z. Panel, Worker, firestore.rules, APK, commit bekliyor.
- [x] 26.12: 1.18.12 (2143) yayinlandi, 29179ad. Telefonda denenmedi. Worker ve firestore.rules bekliyor.
- [x] 26.12: Worker yayinlandi (9fb0746b) + NEURAL_ADMIN_UID. firestore.rules YAYINLANMADI: canlidaki yazmaya kapali surum (2 Kasim) depodakinden farkli.
- [x] 26.12: sunucu yayinlandi (025 ad/e-posta izni). 1.18.13 (2144) APK derlendi, yayinlanmadi.
- [x] 26.12: 1.18.13 (2144) yayinlandi, b3cd4e3. Telefonda denenmedi.
- [x] 26.12: sunucu (026) ve Worker yayinlandi; 1.19.0 (2145) test APK derlendi, yayinlanmadi, commit yok.
- [x] 26.12: 1.19.0 (2145) yayinlandi, 4bf24c8. Telefonda denenmedi.
- [x] 26.12: gun karti ozel gunlerin altina tasindi (APK bekliyor).
- [x] 26.12: 1.20.0 (2146) yayinlandi, 496e7de. Telefonda denenmedi. Telegram botu Claude Code koprusune gecti (kurulum bekliyor).
- [x] 26.12: 1.20.1 (2147) yayinlandi: sohbet sabitle/gizle, panelde Guncelleme mesaji (sunucu+panel canli). Telefonda ve panelde denenmedi.
- [x] 26.12: 1.21.0 (2148) yayinlandi: 16 madde + tema eklemeleri + bilgisayardan kodla panel girisi. Telefonda denenmedi.
- [ ] 26.12: sunucuda gecici boyut sayaci acildi (/var/log/nginx/boyut.log, conf.d/00-neural-boyut.conf). 29.12 sonrasi oku ve kaldir.
- [x] 26.12: 1.21.1 (2149) yayinlandi: veri harcamasi azaltma. Telefonda denenmedi.

- [ ] 31.12: nginx gzip eklendi (server/deploy/nginx.conf). Sunucu acilinca yayinlanacak, nginx -t ile denenecek, boyut sayaciyla olculecek.
- [x] 31.12: internet azaltma (foto uzun kenar 1920, foto/video dokununca iner, yoklama seyrek, content-length). Testler 147 + 392 gecti. APK/yayin yok.
- [x] 31.12: ses/belge/onizleme dokununca iner, video indirme iptali, video+foto kucultme, APK yalniz GitHub, cevrimici sinyali 60 sn (pencere 135 sn). 398 test + debug derleme gecti. APK/yayin yok, telefonda denenmedi.
- [x] 31.12: 1.22.0 Render + Aiven adresiyle yayin.
- [ ] 31.12: bildirim anahtari (Render+Worker), TURN, uyanik tutma.
