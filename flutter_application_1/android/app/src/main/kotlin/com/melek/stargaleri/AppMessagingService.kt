package com.melek.stargaleri

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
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
        // Hiz: bildirim once gosterilir; varis zamani kaydi (yalnizca teshis) sonra yazilir.
        if (message.data["type"] == "chat") showChatNotification(message)
        rememberChatPushReceipt(message)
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
        val seen = getSharedPreferences("chat_push_events", Context.MODE_PRIVATE)
        val eventIds = seen.getStringSet("seen", emptySet())?.toMutableList() ?: mutableListOf()
        if (eventId in eventIds) return
        val active = preferences.getString("flutter.active_chat_source", null)
        val seenAt = preferences.getLong("flutter.active_chat_at", 0L)
        val chatId = message.data["chatId"]
        val viewing = chatId != null && System.currentTimeMillis() - seenAt < 20_000 &&
            (active == chatId || active == "chat/$chatId" || active == "couple/$chatId")
        if (viewing) return
        // "Sadece titresim" acikken bildirim gosterilmez; mesaj bildirimi anahtarindan bagimsizdir.
        if (preferences.getBoolean("flutter.morse_vibration_notifications", false)) {
            MorseVibration.play(this)
            eventIds.add(eventId)
            seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
            return
        }
        // Mesaj bildirimi yalnizca kendi ayarini okur; arama/uyandirma ayarlarindan bagimsizdir.
        if (!preferences.getBoolean("flutter.content_notification_chats", false)) return
        if (!NotificationManagerCompat.from(this).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) return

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

        val customText = preferences.getString("flutter.tmpl_chat_messages", null)?.trim()
        val body = customText?.takeIf { it.isNotEmpty() } ?: "Yeni mesajın var."
        val openApp = PendingIntent.getActivity(
            this,
            898,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(this, "chat_messages_v3")
            .setSmallIcon(R.drawable.ic_stat_neural)
            .setColor(ContextCompat.getColor(this, R.color.notification_accent))
            .setContentTitle("Yeni mesaj")
            .setContentText(body)
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setVibrate(longArrayOf(0, 250, 150, 250))
            .build()
        NotificationManagerCompat.from(this).notify(898, notification)

        eventIds.add(eventId)
        seen.edit().putStringSet("seen", eventIds.takeLast(64).toSet()).apply()
    }
}
