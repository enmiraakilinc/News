package com.melek.stargaleri

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import com.google.firebase.auth.FirebaseAuth
import java.security.MessageDigest

/** The API validates the pair, consent and device before sending this data push. */
class WakeMessageReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra("type") != "wake") return
        if (!context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getBoolean("flutter.alarm_notifications_enabled", true)) return
        val uid = FirebaseAuth.getInstance().currentUser?.uid ?: return
        if (intent.getStringExtra("recipientUid") != uid) return
        val source = intent.getStringExtra("sourceKey") ?: return
        val sender = intent.getStringExtra("senderUid") ?: return
        val sent = intent.getStringExtra("sentAt")?.toLongOrNull() ?: return
        val eventId = intent.getStringExtra("eventId") ?: return
        if (!Regex("^[a-fA-F0-9-]{36}$").matches(eventId)) return
        if (System.currentTimeMillis() - sent !in -30000..90000) return
        if (!Regex("^(chat|couple)/[A-Za-z0-9_-]{1,200}$").matches(source)) return
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel("wakeup_alarm")?.importance == NotificationManager.IMPORTANCE_NONE) return
        val device = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.wakeup_device_id", null) ?: return
        val hash = MessageDigest.getInstance("SHA-256").digest("$source/$device".toByteArray())
            .joinToString("") { "%02x".format(it) }
        if (context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getBoolean("flutter.wakeup_disabled_${uid}_${hash}", false)) return
        if (FirebaseAuth.getInstance().currentUser?.uid != uid) return
        if (!Regex("^[A-Za-z0-9_-]{1,128}$").matches(sender)) return
        if (intent.getStringExtra("deviceId") != device) return
        val prefs = context.getSharedPreferences("wake_received", Context.MODE_PRIVATE)
        val events = prefs.getString("events_$uid", "")!!.split(',').filter { it.isNotEmpty() }
        if (eventId in events) return
        val volume = (intent.getStringExtra("volume")?.toDoubleOrNull() ?: 0.3).coerceIn(0.0, 1.0)
        // Gizli sohbetten gelen uyandirmanin notu bildirimde gorunmez.
        val hidden = source.removePrefix("chat/") in context
            .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.chat_hidden_ids_$uid", "").orEmpty().split(',')
        val note = if (hidden) "" else intent.getStringExtra("note") ?: ""
        val alarm = Intent(context, WakeAlarmService::class.java)
            .putExtra("uid", uid).putExtra("volume", volume).putExtra("note", note)
        try {
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(alarm) else context.startService(alarm)
            prefs.edit().putString("events_$uid", (events.takeLast(19) + eventId).joinToString(",")).apply()
        } catch (_: Exception) { /* OS background restrictions win; never bypass them. */ }
    }
}

class WakeAlarmService : Service() {
    companion object { @Volatile var active = false; private set }
    private var player: MediaPlayer? = null
    private val handler = Handler(Looper.getMainLooper())
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") { stopForeground(true); stopSelf(); return START_NOT_STICKY }
        val local=intent?.action=="local"
        val preference=if(local)"flutter.personal_reminders_enabled" else "flutter.alarm_notifications_enabled"
        if(!getSharedPreferences("FlutterSharedPreferences",MODE_PRIVATE).getBoolean(preference,true)){stopSelf();return START_NOT_STICKY}
        val uid = intent?.getStringExtra("uid")
        val note = intent?.getStringExtra("note")?.trim().orEmpty()
        if (local) { if(!LocalReminders.consume(this,intent?.getStringExtra("reminderId"))){stopSelf();return START_NOT_STICKY} }
        else if (uid == null || FirebaseAuth.getInstance().currentUser?.uid != uid) { stopSelf(); return START_NOT_STICKY }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel("wakeup_alarm", "Uyandırma alarmı", NotificationManager.IMPORTANCE_HIGH)
            channel.setSound(null, null); channel.setShowBadge(false); channel.lockscreenVisibility = Notification.VISIBILITY_SECRET
            manager.createNotificationChannel(channel)
        }
        val screen = PendingIntent.getActivity(this, 1, Intent(this, WakeAlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 33903, Intent(this, WakeAlarmService::class.java).setAction("stop"), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "wakeup_alarm") else Notification.Builder(this)
        val wantsFullScreen = true
        if (wantsFullScreen && (Build.VERSION.SDK_INT < 34 || manager.canUseFullScreenIntent())) notification.setFullScreenIntent(screen, true)
        active = true
        // Yazi kullanicinin "Uyandirma bildirimi yazisi" ayarindan gelir.
        val texts = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val wakeTitle = texts.getString("flutter.wakeup_notification_title", null)?.trim()
            ?.takeIf { it.isNotEmpty() } ?: "Hatırlatma"
        val wakeBody = note.takeIf { it.isNotEmpty() } ?: texts.getString("flutter.wakeup_notification_body", null)?.trim()
            ?.takeIf { it.isNotEmpty() } ?: "Alarm ekranını açmak için dokun."
        startForeground(33902, notification.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(wakeTitle).setContentText(wakeBody)
            .setCategory(Notification.CATEGORY_ALARM).setPriority(Notification.PRIORITY_HIGH)
            .setVisibility(Notification.VISIBILITY_SECRET).setContentIntent(screen).setOngoing(true)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Kapat", stop).build())
        if (player != null) return START_NOT_STICKY
        val volume = (intent?.getDoubleExtra("volume", 0.3) ?: 0.3).coerceIn(0.0, 1.0).toFloat()
        try {
            val audio = MediaPlayer()
            player = audio
            audio.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            audio.setDataSource(this, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM))
            audio.setVolume(volume, volume); audio.isLooping = true
            audio.setOnPreparedListener { it.start() }
            audio.setOnErrorListener { _, _, _ -> stopSelf(); true }
            audio.prepareAsync()
            handler.postDelayed({ stopSelf() }, 20000)
        } catch (_: Exception) { stopSelf() }
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        active = false
        stopForeground(true)
        handler.removeCallbacksAndMessages(null)
        try { player?.release() } catch (_: Exception) {}
        player = null
        super.onDestroy()
    }
}
