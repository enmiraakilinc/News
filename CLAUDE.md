# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# Proje Kuralları ve Ortak Bağlam
- **Mimari:** Frontend ve Backend ayrı klasörlerde yaşar. Ajanlar kendi klasörü dışına çıkmaz.
  - Frontend: `flutter_application_1/` (Android uygulamasi), `admin-panel/` (web panel).
  - Backend: `server/` (Oracle VPS, Node + PostgreSQL), `free-wakeup-worker/` (Cloudflare Worker).
- **API Sözleşmesi:** Önce endpoint ve JSON veri yapıları belirlenir, ardından frontend ve backend paralel kodlanır.
- **Token Tasarrufu:** Tüm projeyi tarama; sadece görevle ilgili dosyaları oku. Gereksiz açıklama yazma, doğrudan çalışan ve temiz kod üret.
- **Doğrulama:** Her değişiklikten sonra ilgili lint/build veya test komutunu çalıştır (asagidaki Komutlar bolumu).

Genel calisma kurallari icin `AGENTS.md` dosyasina da uy (Fish shell, heredoc yok, sadece istenen kapsam).

## Kalici kurallar

1. **Sorular ve onay akisi.** Once kullanicinin sorulari net yanitlanir. Onemli kararlar
   acikca sorulur, cevaba gore ilerlenir. Kullanici onaylamadan sonraki adima gecilmez.
   Her turun sonunda devam edilip edilmeyecegi sorulur.
2. **Rapor formati ve silme onayi.** Aciklama, rapor ve notlar Turkce karakter karisikligi
   olmadan sade harflerle (s, g, u, i, o, c) yazilir. Bir dosya/ozellik/kod silinmeden once:
   ne ise yaradigi, silinirse neyin bozulacagi ve alternatifleri yazilir, onay alinir.
3. **Referans siniri.** `/home/melek/Masaüstü/HesapMakinesi-1.8.9` salt-okunur referanstir;
   icinde hicbir sey degistirilmez. Cozumler oradan bu projenin yapisina uyarlanir, isleyis
   ona benzetilmeye zorlanmaz. Tum duzenlemeler yalnizca bu klasorde yapilir.
4. **Onaysiz yayin yok.** Acik onay olmadan APK uretilmez, GitHub release acilmaz,
   commit/push yapilmaz, Oracle sunucusuna (`158.180.38.94`, `neural-api.service`) veya
   Cloudflare Worker'a deploy yapilmaz. Sunucuda onaysiz yalnizca okuma yapilir. Bir adimin
   onayi sonrakileri kapsamaz; is bitince ozet verilir ve her yayin adimi icin ayri onay istenir.
5. **YAPILACAKLAR.md her istekte guncellenir.** Yeni isler "Aktif isler"e eklenir, biten veya
   gecersiz maddeler oradan cikarilir; tamamlananlar kisa kayit olarak "Gecmis"te kalir.

## Komutlar

```fish
# Flutter (analyze, yoldaki "Masaüstü" yuzunden coker: projeyi ASCII bir gecici klasore kopyalayip orada calistir)
cd flutter_application_1; flutter analyze; flutter test
flutter test test/<dosya>_test.dart            # tek test dosyasi
flutter test --plain-name "<test adi>"         # tek test

# Oracle API (server/)
cd server; npm test                            # node --test test/*.test.mjs
node --test test/write-policy.test.mjs         # tek test dosyasi
node --check src/<dosya>.mjs                   # degisen sunucu dosyalari icin zorunlu

# Cloudflare Worker (free-wakeup-worker/)
cd free-wakeup-worker; npm test; npm run test:rules   # rules: Firestore emulatoru, tools/testing/firebase.json (port 8181)

# Derleme ve yayin (yalnizca onayla)
./tools/releases/build.ps1                     # APK -> artifacts/releases/<surum>/
python tools/releases/publish.py --version <surum> --publish
```

Surum ve build kodu yalnizca `flutter_application_1/pubspec.yaml` icinde degistirilir; her
surum icin ayri betik yazilmaz. Sunucu deploy/dogrulama betikleri `tools/server/`
(`deploy_*.py`, `verify_*.py`, `check_server.py`), Firebase bakim araclari `tools/admin/`
altindadir ve calisma alani kokunden calistirilir. Surum notlari `docs/releases/`.

## Mimari

- **Tek dogru veri kaynagi Oracle (`neural-api`).** Uygulama varsayilan olarak Oracle/PostgreSQL
  birincil modunda derlenir; Firebase'e yalnizca `--dart-define=NEURAL_POSTGRES_PRIMARY=false`
  ile bilerek donulur (`lib/core/data/neural_endpoint.dart`). Firebase Auth, FCM ve eski APK
  uyumlulugu hala kullanilir; eski istemcilerin yazmalari `server/src/mirror.mjs` ile yansitilir.
- **Flutter istemci veri katmani:** `flutter_application_1/lib/core/data/oracle_*.dart`
  (HTTPS istemci, Firestore tip kodlayici, outbox/yazma kuyrugu, birincil store ve islemler).
  Uygulama kodu `lib/app` (kabuk, baslatma, arka plan), `lib/core` (ortak), `lib/features/<ozellik>`.
  `main.dart` icindeki `callbackDispatcher` adi eski WorkManager kayitlari icin korunur.
- **Sunucu (`server/`):** `src/main.mjs` tek HTTP kapisi (okuma/sorgu, SSE canli izleme,
  commit, medya, guncellemeler, admin panel oturumu ve hesap islemleri). Yazma kurallari
  `write_policy.mjs`, belge yolu/yetki `access.mjs`, SQL derleme `query.mjs`. Sema
  `server/sql/NNN_*.sql` sirali migration'lardir; satir guvenligi (RLS) `002_read_access.sql`
  ve sonrakilerde. Ortam `../.env`'den okunur. Ayrinti: `server/README.md`, `docs/SUNUCU_GECISI.md`.
- **Firestore kurallari:** kokteki `firestore.rules` aktif kurallardir; `publish.py` bunlari degistirmez.
- **Korunan davranislar:** Android paket kimligi, imza, Firebase yollari, SharedPreferences
  anahtarlari, sifreli icerik bicimleri ve medya sureleri (48 saat) degistirilmez; eski veriler
  silinmez. Ayrinti: `docs/ARCHITECTURE.md`.
- `server/src/watch_delta.mjs` ve `/v1/watch` saat uygulamasi degil canli veri akisidir;
  silinmez. Saat destegi siniri: `docs/WATCH_MODULE.md`.
- `archive/`, `artifacts/`, `private/` Git disindadir. Dosya rehberi: `docs/DOSYA_REHBERI.md`.
