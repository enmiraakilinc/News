package com.melek.stargaleri

import android.annotation.SuppressLint
import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.os.*
import androidx.core.app.NotificationCompat

/**
 * Canlı konum paylaşılırken süreci ayakta tutar. Konumu Dart tarafı okuyup yazar.
 * Bildirim ve kanal adı bilerek konumdan söz etmez.
 */
class LocationShareService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private val expire = Runnable { stopSelf() }
    override fun onBind(intent: Intent?) = null

    @SuppressLint("MissingPermission")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val millis = intent?.getLongExtra("millis", 0L) ?: 0L
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                val channel = NotificationChannel(CHANNEL, "Arka plan çalışması", NotificationManager.IMPORTANCE_LOW)
                channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
            }
            val open = PendingIntent.getActivity(this, 1851, Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val notification = NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_neural)
                .setContentTitle("Neural Haber")
                .setContentText(intent?.getStringExtra("text"))
                .setContentIntent(open).setOngoing(true).setSilent(true)
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .build()
            if (Build.VERSION.SDK_INT >= 29) startForeground(1850, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            else startForeground(1850, notification)
            if (millis <= 0L) { stopSelf(); return START_NOT_STICKY }
            // Dart tarafı durdurmasa da süre dolunca kapanır.
            handler.removeCallbacks(expire)
            handler.postDelayed(expire, millis)
            wakeLock?.let { if (it.isHeld) it.release() }
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Neural:LocationShare")
                .apply { setReferenceCounted(false); acquire(millis) }
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        handler.removeCallbacks(expire)
        wakeLock?.let { if (it.isHeld) it.release() }; wakeLock = null
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
        else { @Suppress("DEPRECATION") stopForeground(true) }
        super.onDestroy()
    }

    private companion object { const val CHANNEL = "background_session" }
}
