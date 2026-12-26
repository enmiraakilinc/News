package com.melek.stargaleri

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

/**
 * FCM's service entry point receives data-only wake messages even without a
 * running Dart isolate. The protected receiver still validates consent,
 * membership, freshness, notification settings and duplicate event IDs.
 * Inheriting Flutter's service preserves onNewToken/onTokenRefresh.
 */
class AppMessagingService : FlutterFirebaseMessagingService() {
    override fun onCreate() {
        // Arka plandaki Dart tarafi ayarlari okumadan once onarim.
        FlutterPrefsRepair.repair(this)
        super.onCreate()
    }

    override fun onMessageReceived(message: RemoteMessage) {
        // 1.18.6 sirasi geri getirildi: once varis kaydi, sonra bildirim. Bildirimde
        // bir hata olursa servis cokmez; kayit ve Dart tarafi yine calisir.
        try { rememberChatPushReceipt(message) } catch (error: Throwable) {
            Log.w(TAG, "chat receipt failed", error)
        }
        if (message.data["type"] == "chat") {
            try { showChatNotification(message) } catch (error: Throwable) {
                Log.w(TAG, "chat notification failed", error)
            }
        }
        if (message.data["type"] == "heart" || message.data["type"] == "turn") {
            try { showQuietNotification(message) } catch (error: Throwable) {
                Log.w(TAG, "quiet notification failed", error)
            }
        }
        val receiver = when (message.data["type"]) {
            "wake" -> WakeMessageReceiver::class.java
            "voice_call", "voice_call_end" -> VoiceMessageReceiver::class.java
            else -> null
        }
        if (receiver != null) {
            val wake = Intent(this, receiver)
            message.data.forEach { (key, value) -> wake.putExtra(key, value) }
            // Explicit, same-UID broadcast; no public or unprotected entry point.
            sendBroadcast(wake)
        }
        super.onMessageReceived(message)
    }

    /** Keep the device-arrival time until the Dart background handler commits it. */
    private fun rememberChatPushReceipt(message: RemoteMessage) {
        if (message.data["type"] != "chat") return
        val eventId = message.data["eventId"] ?: return
        val safeId = eventId.replace(Regex("[^A-Za-z0-9_-]"), "_").take(128)
        if (safeId.isEmpty()) return
        val preferences = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        // Kimlik listesi Flutter deposunda TUTULMAZ: oradaki kume degeri
        // eklenti tarafindan cevrilip tum ayarlari okunamaz hale getiriyordu.
        val receipts = getSharedPreferences("chat_push_receipts", Context.MODE_PRIVATE)
        val ids = (receipts.getString("ids", "") ?: "")
            .split(',').filter { it.isNotEmpty() }.toMutableList()
        val receiptKey = "flutter.chat_push_received_$safeId"
        val editor = preferences.edit()
            .putLong(receiptKey, System.currentTimeMillis())
        ids.remove(safeId)
        ids.add(safeId)
        if (ids.size > 128) {
            val expired = ids.take(ids.size - 128)
            expired.forEach { editor.remove("flutter.chat_push_received_$it") }
            ids.removeAll(expired.toSet())
        }
        editor.remove("flutter.chat_push_receipt_ids").apply()
        receipts.edit().putString("ids", ids.joinToString(",")).apply()
    }

    private fun showChatNotification(message: RemoteMessage) {
        val recipient = message.data["recipientUid"] ?: return
        val eventId = message.data["eventId"] ?: return
        val preferences = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (preferences.getString("flutter.my_uid", null) != recipient) return
        val seen = getSharedPreferences(EVENTS_FILE, Context.MODE_PRIVATE)
        val eventIds = seen.getStringSet("seen", emptySet())?.toMutableList() ?: mutableListOf()
        if (eventId in eventIds) return
        // Uygulama acikken (hangi ekranda olursa olsun) bildirim ve titresim yok:
        // sohbet ekrani canli yenilenir, listedeki sayaclar zaten guncellenir.
        if (AppVisibility.foreground) {
            Log.i(TAG, "chat push: app in foreground, silent")
            eventIds.add(eventId)
            seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
            return
        }
        val active = preferences.getString("flutter.active_chat_source", null)
        val seenAt = preferences.getLong("flutter.active_chat_at", 0L)
        val chatId = message.data["chatId"]
        val viewing = chatId != null && System.currentTimeMillis() - seenAt < 20_000 &&
            (active == chatId || active == "chat/$chatId" || active == "couple/$chatId")
        if (viewing) return
        // "Sadece titresim" acikken bildirim gosterilmez; mesaj bildirimi anahtarindan bagimsizdir.
        if (preferences.getBoolean("flutter.morse_vibration_notifications", false)) {
            MorseVibration.play(this)
            // FCM, ekranda hicbir bildirime donusmeyen yuksek oncelikli mesajlari
            // bir sure sonra dusuk oncelige indirir (telefon uykudayken dakikalarca
            // gecikme, "ilk 1-2 mesajdan sonra titresim gelmiyor"). Bu yuzden en
            // dusuk onemde, sessiz, durum cubugunda simgesi olmayan ve 3 sn sonra
            // kendiliginden kalkan bir bildirim de birakilir.
            try { postVibrationTrace() } catch (error: Throwable) {
                Log.w(TAG, "vibration trace failed", error)
            }
            eventIds.add(eventId)
            seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
            return
        }
        // Mesaj bildirimi yalnizca kendi ayarini okur; arama/uyandirma ayarlarindan bagimsizdir.
        if (!preferences.getBoolean("flutter.content_notification_chats", false)) {
            Log.i(TAG, "chat push: message notifications off in settings"); return
        }
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) {
            Log.i(TAG, "chat push: notifications blocked by system"); return
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) { Log.i(TAG, "chat push: POST_NOTIFICATIONS not granted"); return }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            // v2 "varsayilan" onemdeydi: ustte acilmiyor, bazi telefonlarda sessizce
            // listeye dusuyordu. Kanal onemi sonradan degistirilemedigi icin yeni kanal.
            // Kanal yalnizca yoksa kurulur; her mesajda silip kurmak gereksiz is yapiyordu.
            if (manager.getNotificationChannel("chat_messages_v3") == null) {
                manager.deleteNotificationChannel("chat_messages_v2")
                manager.createNotificationChannel(
                    NotificationChannel("chat_messages_v3", "Mesajlar", NotificationManager.IMPORTANCE_HIGH).apply {
                        enableVibration(true)
                        vibrationPattern = longArrayOf(0, 250, 150, 250)
                    }
                )
            }
        }

        // Gizli sohbette kullanicinin ozel metni de kullanilmaz; isim icerebilir.
        val hidden = chatId != null && chatId in
            preferences.getString("flutter.chat_hidden_ids_$recipient", "").orEmpty().split(',')
        val customText = if (hidden) null
            else preferences.getString("flutter.tmpl_chat_messages", null)?.trim()
        val baseBody = customText?.takeIf { it.isNotEmpty() } ?: "Yeni mesajın var."
        // Kok sebep (ilk 1-2 mesajdan sonra ses/titresim yok): her mesaj ayni
        // numarali (898), ayni metinli bildirimi guncelliyordu. Android icerigi
        // degismeyen guncellemede yeniden ses/titresim vermeyebilir. Artik eski
        // bildirim kaldirilip sayili yeni bildirim gosterilir; sayac uygulama
        // acilinca sifirlanir (AppVisibility).
        val unseen = seen.getInt(UNSEEN_KEY, 0) + 1
        seen.edit().putInt(UNSEEN_KEY, unseen).apply()
        val body = if (unseen > 1) "$baseBody ($unseen)" else baseBody
        val openApp = PendingIntent.getActivity(
            this,
            898,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, "chat_messages_v3")
            .setSmallIcon(smallIcon())
            .setColor(ContextCompat.getColor(this, R.color.notification_accent))
            .setContentTitle("Yeni mesaj")
            .setContentText(body)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setVibrate(longArrayOf(0, 250, 150, 250))
            .setOnlyAlertOnce(false)
            .setNumber(unseen)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .build()
        val notifications = NotificationManagerCompat.from(this)
        notifications.cancel(CHAT_NOTIFICATION_ID)
        notifications.notify(CHAT_NOTIFICATION_ID, notification)

        eventIds.add(eventId)
        seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
    }

    /** "Aklimdasin" ve "sira sende": sessiz kanal, uyandirmadan ve mesajdan ayri. */
    private fun showQuietNotification(message: RemoteMessage) {
        val heart = message.data["type"] == "heart"
        val eventId = message.data["eventId"] ?: return
        val preferences = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (preferences.getString("flutter.my_uid", null) != message.data["recipientUid"]) return
        val kind = if (heart) "heart" else "questions"
        // Ayar hic yazilmadiysa Dart tarafi gibi eski ortak anahtara bakilir.
        val enabled = preferences.getBoolean(
            "flutter.content_notification_$kind",
            preferences.getBoolean("flutter.push_bar_enabled", false)
        )
        if (!enabled) return
        val seen = getSharedPreferences(EVENTS_FILE, Context.MODE_PRIVATE)
        val eventIds = seen.getStringSet("seen", emptySet())?.toMutableList() ?: mutableListOf()
        if (eventId in eventIds) return
        eventIds.add(eventId)
        seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
        // Uygulama acikken soru zaten ekranda gorulur; kalbin ise baska izi yok.
        if (!heart && AppVisibility.foreground) return
        if (preferences.getBoolean("flutter.morse_vibration_notifications", false)) {
            MorseVibration.play(this)
            postVibrationTrace()
            return
        }
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(
                NotificationChannel(QUIET_CHANNEL, "Sessiz güncellemeler", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val custom = preferences.getString("flutter.tmpl_$kind", null)?.trim()
        val text = custom?.takeIf { it.isNotEmpty() } ?: when {
            preferences.getBoolean("flutter.notif_disguised", false) -> "Yeni bir güncelleme mevcut."
            heart -> "Aklımdasın ❤️"
            else -> "Sıra sende"
        }
        // Gönderenin seçtiği renk; yazıda kalp yoksa (gizli mod) hiçbir şey eklenmez.
        val body = if (heart) text.replace("❤️", heartEmoji(message.data["color"])) else text
        val id = if (heart) HEART_NOTIFICATION_ID else QUESTION_NOTIFICATION_ID
        val openApp = PendingIntent.getActivity(
            this,
            id,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, QUIET_CHANNEL)
            .setSmallIcon(smallIcon())
            .setColor(ContextCompat.getColor(this, R.color.notification_accent))
            .setContentTitle("Güncelleme")
            .setContentText(body)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .build()
        NotificationManagerCompat.from(this).notify(id, notification)
        // Arka plan kontrolu ayni cevap icin ikinci bildirim basmasin.
        if (!heart) preferences.edit().putLong("flutter.seen_questions", 1L).apply()
    }

    private fun heartEmoji(color: String?): String = when (color) {
        "orange" -> "🧡"
        "yellow" -> "💛"
        "green" -> "💚"
        "blue" -> "💙"
        "purple" -> "💜"
        "black" -> "🖤"
        "white" -> "🤍"
        "brown" -> "🤎"
        else -> "❤️"
    }

    /**
     * Tek renk bildirim ikonu. Cizilemezse (bazi uretici arayuzleri vektoru
     * reddedebilir) sistemin kendi mesaj ikonuna donulur; bildirim kaybolmaz.
     * Not: uygulama simgesi (mipmap ic_neural) 1.18.7'den beri uyarlanabilir
     * simgedir ve bildirim ikonu olarak kullanilmamalidir.
     */
    private fun smallIcon(): Int = try {
        if (ContextCompat.getDrawable(this, R.drawable.ic_stat_neural) != null) {
            R.drawable.ic_stat_neural
        } else android.R.drawable.sym_action_chat
    } catch (_: Throwable) {
        android.R.drawable.sym_action_chat
    }

    /** "Sadece titresim" icin gorunmeyen, sessiz, kisa omurlu iz bildirimi. */
    private fun postVibrationTrace() {
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(TRACE_CHANNEL) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(TRACE_CHANNEL, "Sessiz iz", NotificationManager.IMPORTANCE_MIN).apply {
                        enableVibration(false)
                        setSound(null, null)
                        setShowBadge(false)
                    }
                )
            }
        }
        val trace = NotificationCompat.Builder(this, TRACE_CHANNEL)
            .setSmallIcon(smallIcon())
            .setContentTitle("Neural Haber")
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setSilent(true)
            .setVisibility(NotificationCompat.VISIBILITY_SECRET)
            .setTimeoutAfter(3000)
            .setAutoCancel(true)
            .build()
        NotificationManagerCompat.from(this).notify(TRACE_NOTIFICATION_ID, trace)
    }

    companion object {
        private const val TAG = "NeuralChatPush"
        private const val TRACE_CHANNEL = "chat_vibration_trace_v1"
        private const val TRACE_NOTIFICATION_ID = 899
        const val CHAT_NOTIFICATION_ID = 898
        private const val QUIET_CHANNEL = "quiet_updates_v1"
        private const val QUESTION_NOTIFICATION_ID = 897
        private const val HEART_NOTIFICATION_ID = 904
        const val UNSEEN_KEY = "unseen_count"
        const val EVENTS_FILE = "chat_push_events"
    }
}
