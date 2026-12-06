# Saat modülü — genişleme sınırı (henüz kod yok)

Hedef: **Huawei Watch Fit 2-BDB (HarmonyOS / Lite Wearable)** üzerinden
sohbet mesajlarını okumak ve kısa mesaj yazmak.

Eski deneme (`watch_app/`, `server/src/watch.mjs`, `/api/watch/*`) kaldırıldı:
jetonu URL'de taşıyordu, gerekli `neural.watch_tokens` tablosu sunucuda yoktu,
yazma kurallarını (`write_policy.mjs`) ve silinmiş hesap kontrolünü atlıyordu.

> **Karıştırma:** `server/src/watch_delta.mjs` ve `/v1/watch` saatle ilgili
> değildir; uygulamanın canlı veri akışıdır (SSE). Bunlara dokunulmaz.

## Donanım kısıtı (tasarımdan önce doğrulanmalı)

Watch Fit 2'de Wi-Fi ve eSIM/LTE yoktur; internete yalnızca Bluetooth ile
eşleşmiş telefon (Huawei Health) üzerinden çıkar. "Telefonsuz" kullanım bu
modelde donanım olarak mümkün görünmüyor; telefon cebinde/yakında olup
uygulamanın açılmasına gerek kalmaması hedeflenebilir. Saat kodu yazılmadan
önce cihazda `@system.fetch` erişimi denenmeli.

## Sunucu sınırı (neural-api)

Yeni kod yalnızca şu yerlere eklenecek:

| Parça | Yer | Kural |
|---|---|---|
| Uç noktalar | `server/src/watch_api.mjs` (yeni), `main.mjs`'de tek `if(url.pathname.startsWith('/api/watch/v1/'))` satırı | Başka modüle dağılmaz |
| Eşleştirme | Uygulamada oturum açmış kullanıcı kısa ömürlü (5 dk) bir kod üretir; saat bu kodu kalıcı cihaz jetonuna çevirir | Jeton yalnızca `Authorization` başlığında, asla URL'de |
| Saklama | `server/sql/0NN_watch_devices.sql`: `neural.watch_devices(uid, token_hash, label, created_at, last_seen_at, revoked_at)` | Jetonun yalnızca SHA-256 özeti tutulur; tabloyu migrasyon açar, kod `CREATE TABLE` çalıştırmaz |
| Yetki | Her istekte `deleted_accounts` + `revoked_at` kontrolü | `authenticateActive` ile aynı davranış |
| Okuma | `GET /api/watch/v1/chats`, `GET /api/watch/v1/chats/:id/messages?after=` | Az veri: son 20 mesaj, yalnızca metin, `ETag`/`after` imleci |
| Yazma | `POST /api/watch/v1/chats/:id/messages` | `commit.mjs` + `write_policy.mjs` üzerinden; sonra `services.notifyChatMessages` |
| İptal | Uygulama ayarlarında "Bağlı saatler" → iptal | `revoked_at` doldurulur |

## İstemci tarafı

- Saat projesi ayrı klasörde (`watch_app/`) yeniden oluşturulur; sunucu adresi
  derleme ayarıdır, jeton cihaza eşleştirmede yazılır.
- Flutter uygulamasına yalnızca "Bağlı saatler" ayar ekranı eklenir; sohbet
  akışı değişmez.
