# Yapilacaklar

Son guncelleme: 6 Aralik 2026 (surum 1.18.2+2133 yayinlandi).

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
- [ ] Cloudflare (wrangler) oturumunda `billing:write` izni eksik uyarisi var;
  is engellemiyor, istenirse `wrangler login` ile yenilenir.
