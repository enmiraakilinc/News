package com.melek.stargaleri

import android.content.Context

/**
 * Uygulama ekrani su an gorunur mu? MainActivity onStart/onStop ile tutulur.
 * - Ayni islemdeki FCM servisi (AppMessagingService) [foreground] alanina bakar.
 * - Dart arka plan gorevleri (Workmanager) ayri izolatta calistigi icin ayni
 *   bilgi "flutter.app_visible_since" ayarina da yazilir (notif_prefs.dart).
 * Uygulama on plandayken sohbet/icerik bildirimi ve titresim gosterilmez.
 */
object AppVisibility {
    @Volatile
    var foreground: Boolean = false
        private set

    fun mark(context: Context, visible: Boolean) {
        foreground = visible
        try {
            val editor = context.getSharedPreferences(FlutterPrefsRepair.FILE, Context.MODE_PRIVATE).edit()
            if (visible) editor.putLong(KEY, System.currentTimeMillis()) else editor.remove(KEY)
            editor.apply()
        } catch (_: Throwable) { /* yalnizca bildirim susturma bilgisi */ }
        if (!visible) return
        // Uygulama acildi: bekleyen mesaj bildirimi kalkar, sayac sifirlanir.
        try {
            context.getSharedPreferences(AppMessagingService.EVENTS_FILE, Context.MODE_PRIVATE)
                .edit().putInt(AppMessagingService.UNSEEN_KEY, 0).apply()
            androidx.core.app.NotificationManagerCompat.from(context)
                .cancel(AppMessagingService.CHAT_NOTIFICATION_ID)
        } catch (_: Throwable) { }
    }

    private const val KEY = "flutter.app_visible_since"
}
