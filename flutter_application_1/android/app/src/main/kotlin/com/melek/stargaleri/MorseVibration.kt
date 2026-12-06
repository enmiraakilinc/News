package com.melek.stargaleri

import android.app.NotificationManager
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Bildirimsiz, yalnizca titresim. Bildirim kanali acmaz, bildirim gostermez.
 * Titresim deseni arkadasin uygulamasindaki "durtme" deseninden alindi
 * (yaklasik 0,5 sn, alti kisa vurus); islevi alinmadi.
 */
object MorseVibration {
    private val timings = longArrayOf(0, 52, 64, 52, 64, 22, 64, 22, 64, 22, 64, 22)
    private val amplitudes = intArrayOf(0, 140, 0, 140, 0, 140, 0, 140, 0, 140, 0, 140)
    private const val OLD_CHANNEL = "morse_hm_v3"

    fun play(context: Context) {
        removeOldChannel(context)
        // Telefon tamamen sessiz profildeyse titremez; ses profiline uyar.
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (audio.ringerMode == AudioManager.RINGER_MODE_SILENT) return
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "neural:vibrate")
        wake.setReferenceCounted(false)
        wake.acquire(800)
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (vibrator.hasAmplitudeControl()) {
                vibrator.vibrate(VibrationEffect.createWaveform(timings, amplitudes, -1))
            } else {
                vibrator.vibrate(VibrationEffect.createWaveform(timings, -1))
            }
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(timings, -1)
        }
    }

    /** Eski surumlerin actigi "Titresim bildirimi" kanalini sistem ayarlarindan kaldirir. */
    private fun removeOldChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(OLD_CHANNEL) != null) manager.deleteNotificationChannel(OLD_CHANNEL)
        } catch (error: Exception) {
        }
    }
}
