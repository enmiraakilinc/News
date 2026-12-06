# Yapilacaklar

Son guncelleme: 6 Aralik 2026 (surum 1.18.2+2133 yayinlandi; telefon testi sonrasi isler eklendi).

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
