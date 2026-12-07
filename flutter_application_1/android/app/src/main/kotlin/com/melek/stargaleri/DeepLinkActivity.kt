package com.melek.stargaleri

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager

/**
 * `neuralscope://open` (web paneldeki "Uygulamaya gec") icin gorunmez ara ekran.
 *
 * Kok sebep (son kullanilanlarda 2 kart): baglanti tarayicidan acilinca singleTop
 * MainActivity tarayicinin gorevi (task) icinde ikinci bir kopya olarak
 * baslatiliyordu; tarayici karti uygulamayi gosteriyor, kendi kartimiz da
 * duruyordu. Bu ekran uygulamayi kendi gorevinde one getirir (varsa ayni kopya,
 * onNewIntent) ve hemen kapanir; tarayicinin gorevinde iz kalmaz.
 * Veri tasinmaz; uygulama yalnizca on plana gelir.
 */
class DeepLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Hicbir sey cizmez; yine de diger ekranlar gibi ekran goruntusune kapali.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
        )
        finish()
    }
}
