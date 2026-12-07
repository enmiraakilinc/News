# Proje kurallari (kalici)

Bu kurallar her oturumda gecerlidir. Genel calisma kurallari icin `AGENTS.md` dosyasina da uy.

1. **Sorular ve onay akisi.** Once kullanicinin sorulari net yanitlanir. Onemli kararlar
   ve sorular varsa acikca sorulur, cevaba gore ilerlenir. Kullanici onaylamadan veya
   yonlendirmeden sonraki adima gecilmez. Her turun sonunda devam edilip edilmeyecegi
   sorulur. Kullanicinin bunu ayrica hatirlatmasi beklenmez.

2. **Rapor formati ve silme onayi.** Tum aciklamalar, raporlar ve notlar Turkce karakter
   karisikligi olmayacak sekilde sade harflerle (s, g, u, i, o, c) ve anlasilir yazilir.
   Herhangi bir dosya, ozellik veya kod silinmeden once: ne ise yaradigi, silinirse neyin
   bozulabilecegi ve alternatifleri yazilir, onay alinir.

3. **Referans ve deploy siniri.**
   - `/home/melek/Masaüstü/HesapMakinesi-1.8.9` (arkadasin projesi) sadece salt-okunur
     referanstir; icinde hicbir dosya degistirilmez, silinmez, tasinmaz, yeni dosya
     yazilmaz. Bu uygulamanin isleyisi ona benzetilmeye zorlanmaz; kendi isleyisimiz
     korunur. Takilinan veya yavaslanan yerlerde o projedeki cozume bakilir ve bu
     projenin yapisina uyarlanir. Tum duzenlemeler yalnizca
     `/home/melek/Masaüstü/News-main-` icinde yapilir.
   - APK uretimi (`github.com/enmiraakilinc/News`) ve Oracle sunucusuna
     (`158.180.38.94` / `neural-api.service`) deploy en son adimda ve ayrica acik onay
     alinarak yapilir. Sunucuda onaysiz yalnizca okuma (kontrol) yapilir.

4. **Onaysiz yayin yok.** Kullanici o adim icin acikca onay vermedikce kendiliginden APK
   uretilmez, GitHub release acilmaz, commit/push yapilmaz, sunucuya (`158.180.38.94`) veya
   Cloudflare Worker'a deploy yapilmaz. Bir adimin onayi sonraki adimlari kapsamaz.
   Istenen degisiklikler bitince kisa bir ozet verilir ve commit/push, APK uretimi ve yayin
   adimlari icin ayri ayri onay istenir.

5. **YAPILACAKLAR.md her istekte guncel tutulur.** Yeni istekler geldiginde, kullanici o
   mesajda ayrica soylemese bile `YAPILACAKLAR.md` guncellenir: yeni isler "Aktif isler"
   bolumune eklenir, biten veya gecerliligini yitiren maddeler oradan cikarilir; tamamlanan
   isler kisa kayit olarak "Gecmis" bolumunde kalir.

## Teknik notlar

- Tek dogru veri kaynagi Oracle (`neural-api`). Uygulama varsayilan olarak Oracle
  modunda derlenir; Firebase'e yalnizca `--dart-define=NEURAL_POSTGRES_PRIMARY=false`
  ile bilerek donulur (`lib/core/data/neural_endpoint.dart`).
- `flutter analyze` / `dart analyze`, klasor yolundaki "Masaüstü" yuzunden coker;
  projeyi ASCII bir gecici klasore kopyalayip orada calistir.
- `server/src/watch_delta.mjs` ve `/v1/watch` saat uygulamasi degil, canli veri akisidir;
  silinmez. Saat destegi icin sinir: `docs/WATCH_MODULE.md`.
