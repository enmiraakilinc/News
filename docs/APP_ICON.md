# Uygulama simgesi ve bildirim ikonu

## Launcher simgesi (her telefon sekli)
- Android 8+ (API 26+): `res/mipmap-anydpi-v26/ic_neural.xml` ve `ic_neural_round.xml`
  uyarlanabilir simgedir. Zemin `@color/ic_neural_background` (#0C1726), on katman
  `mipmap-*/ic_neural_foreground.png` (108dp katman, butun icerik 66dp guvenli dairenin icinde).
  Launcher daire, kare, yuvarlatilmis kare veya damla kullansa da yazi ve amblem kesilmez.
- Android 13+ temali simge: `monochrome` katmani `drawable/ic_stat_neural_inset.xml`.
- Android 7 (API 24-25): `mipmap-*/ic_neural.png` (yuvarlatilmis kare, seffaf kose)
  ve `ic_neural_round.png` (daire).
- Uretim: `python3 -I tools/app_icon/make_launcher_icons.py flutter_application_1/assets/icon.png <cikis>`
  sonra `mipmap-*` klasorlerine kopyala.
- `flutter_launcher_icons` araci YENIDEN CALISTIRILMAMALI: eski beyaz koseli simgeyi geri yazar.

## Bildirim ikonu
- Android bildirim cubugundaki kucuk ikonu yalnizca saydamlik (alfa) olarak cizer. Renkli ve
  tamamen opak kare simge (`@mipmap/ic_neural`) bu yuzden cubukta beyaz/gri bir kare olarak
  gorunuyor veya hic secilmiyordu.
- Simdi tum uygulama bildirimleri `@drawable/ic_stat_neural` (beyaz, saydam zeminli vektor,
  kaynagi `tools/app_icon/ic_stat_neural.svg`) kullanir; vurgu rengi `@color/notification_accent`.
- `res/raw/keep.xml` ikonun kaynak kucultmede silinmesini engeller (Dart tarafi adla cagirir).
