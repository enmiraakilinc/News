package com.melek.stargaleri

import android.view.WindowManager
import android.os.Bundle
import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.Manifest
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.video.LocalVideoTrack

class MainActivity : FlutterActivity() {
    private val callVideoProcessors = mutableMapOf<String, Pair<LocalVideoTrack, CallVideoBackgroundProcessor>>()
    private var bluetoothPermissionResult: MethodChannel.Result? = null
    private val bluetoothPermissionRequestCode = 7102
    var microphoneStartAllowed = false; private set
    override fun onResume() {
        super.onResume()
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        microphoneStartAllowed = true
    }
    override fun onPause() { microphoneStartAllowed = false; super.onPause() }
    // Uygulama gorunurken sohbet bildirimi/titresimi gosterilmez (AppMessagingService).
    override fun onStart() { super.onStart(); AppVisibility.mark(this, true) }
    override fun onStop() { AppVisibility.mark(this, false); super.onStop() }

    private lateinit var videoParts: VideoParts
    private val secureChannel = "app/secure_screen"
    private var locationResult: MethodChannel.Result? = null
    private var ownsLocationService = false
    private var locationListener: LocationListener? = null
    private val locationHandler = Handler(Looper.getMainLooper())
    private var locationTimeout: Runnable? = null

    @Suppress("DEPRECATION")
    private fun audioOutputs(): List<Map<String, Any>> {
        val manager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val devices = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            manager.availableCommunicationDevices
        } else {
            manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).filter {
                it.type in setOf(
                    AudioDeviceInfo.TYPE_BUILTIN_EARPIECE,
                    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
                    AudioDeviceInfo.TYPE_WIRED_HEADSET,
                    AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                    AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                    AudioDeviceInfo.TYPE_USB_HEADSET
                )
            }
        }
        return devices.map { device ->
            val type = when (device.type) {
                AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "earpiece"
                AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
                AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "wired"
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bluetooth"
                AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
                else -> "other"
            }
            val fallback = when (type) {
                "earpiece" -> "Telefon"
                "speaker" -> "Hoparlör"
                "wired" -> "Kablolu kulaklık"
                "bluetooth" -> "Bluetooth kulaklık"
                "usb" -> "USB kulaklık"
                else -> "Ses çıkışı"
            }
            mapOf(
                "id" to device.id,
                "type" to type,
                "label" to device.productName.toString().takeIf { it.isNotBlank() } .orEmpty().ifBlank { fallback },
                "selected" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    manager.communicationDevice?.id == device.id
                } else {
                    type == "bluetooth" && manager.isBluetoothScoOn ||
                        type == "speaker" && manager.isSpeakerphoneOn
                }
            )
        }
    }

    @Suppress("DEPRECATION")
    private fun selectAudioOutput(id: Int): Boolean {
        val manager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val device = manager.availableCommunicationDevices.firstOrNull { it.id == id }
                ?: return false
            return manager.setCommunicationDevice(device)
        }
        val device = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull { it.id == id }
            ?: return false
        when (device.type) {
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> {
                manager.isSpeakerphoneOn = false
                manager.startBluetoothSco()
                manager.isBluetoothScoOn = true
            }
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> {
                manager.stopBluetoothSco()
                manager.isBluetoothScoOn = false
                manager.isSpeakerphoneOn = true
            }
            else -> {
                manager.stopBluetoothSco()
                manager.isBluetoothScoOn = false
                manager.isSpeakerphoneOn = false
            }
        }
        return true
    }

    private fun finishLocation(location: Location?, code: String = "unavailable") {
        val result = locationResult ?: return
        locationResult = null
        locationTimeout?.let { locationHandler.removeCallbacks(it) }
        locationTimeout = null
        locationListener?.let {
            (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(it)
        }
        locationListener = null
        if (location == null) result.error(code, "Konum alinamadi", null)
        else result.success(mapOf("latitude" to location.latitude, "longitude" to location.longitude))
    }

    @Suppress("MissingPermission", "DEPRECATION")
    private fun readLocation() {
        if (locationResult == null) return
        val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val precise = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        fun recent(maxAge: Long) = manager.getProviders(true).mapNotNull { provider ->
            try { manager.getLastKnownLocation(provider) } catch (_: SecurityException) { null }
        }.filter { System.currentTimeMillis() - it.time in 0..maxAge }
            .minByOrNull { it.accuracy }
        // "O anki konum": yalnizca cok taze kayit beklemeden kullanilir.
        recent(30000)?.let { finishLocation(it); return }
        // Tek saglayiciya guvenilmez: ag konumu bircok telefonda bos doner, GPS
        // kapali alanda gec kalir. Acik olanlarin hepsi dinlenir, ilk gelen alinir.
        val providers = manager.getProviders(true).filter {
            it != LocationManager.PASSIVE_PROVIDER && (precise || it != LocationManager.GPS_PROVIDER)
        }
        if (providers.isEmpty()) { finishLocation(null, "disabled"); return }
        val listener = object : LocationListener {
            override fun onLocationChanged(location: Location) { finishLocation(location) }
            override fun onProviderDisabled(provider: String) {}
            override fun onProviderEnabled(provider: String) {}
            @Deprecated("Eski Android surumleri cagirir")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        locationListener = listener
        for (provider in providers) {
            try { manager.requestLocationUpdates(provider, 0L, 0f, listener, Looper.getMainLooper()) }
            catch (_: Exception) {}
        }
        // Sure izin penceresi kapandiktan sonra baslar; dolarsa en fazla 2 dakikalik kayit kullanilir.
        val timeout = Runnable { finishLocation(recent(120000), "timeout") }
        locationTimeout = timeout
        locationHandler.postDelayed(timeout, 20000)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == bluetoothPermissionRequestCode) {
            bluetoothPermissionResult?.success(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            )
            bluetoothPermissionResult = null
            return
        }
        if (requestCode != 7101 || locationResult == null) return
        if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) readLocation()
        else finishLocation(null, "denied")
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (!CallRingtone.activityResult(this, requestCode, resultCode, data))
            super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        CallRingtone.detach()
        if (MicrophoneSessionService.mode == "voice") stopService(android.content.Intent(this, MicrophoneSessionService::class.java))
        MicrophoneSessionBridge.channel?.setMethodCallHandler(null)
        MicrophoneSessionBridge.channel = null
        VoiceCallBridge.channel = null
        if (::videoParts.isInitialized) videoParts.close()
        finishLocation(null, "cancelled")
        // Flutter motoru kapanınca konum güncellenemez. Hemen kapanan ikinci kopya servise dokunmaz.
        if (ownsLocationService) stopService(android.content.Intent(this, LocationShareService::class.java))
        callVideoProcessors.values.forEach { (track, processor) ->
            runCatching { track.removeProcessor(processor) }
            runCatching { processor.close() }
        }
        callVideoProcessors.clear()
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        // Widget provider was removed from the manifest; discard its old data.
        getSharedPreferences("counter_widget", Context.MODE_PRIVATE).edit().clear().apply()
        // Flutter ayarlari okumadan once bozuk liste kayitlari onarilir.
        FlutterPrefsRepair.repair(this)
        // Bilinen Android durumu: kurulum/guncelleme ekranindaki "Ac" ile acilan uygulama,
        // sonra ana ekran simgesine basilinca ayni gorevde ikinci bir kopya baslatir.
        // Gorevin kokunde degilsek ve bu bir ana ekran acilisiysa mevcut kopya one gelir,
        // yenisi kapanir (son kullanilanlarda tek kart, tek Flutter motoru).
        val launch = intent
        if (!isTaskRoot && launch?.action == android.content.Intent.ACTION_MAIN &&
            launch.hasCategory(android.content.Intent.CATEGORY_LAUNCHER)
        ) {
            super.onCreate(savedInstanceState)
            finish()
            return
        }
        super.onCreate(savedInstanceState)
        VoiceCallBridge.capture(this, intent)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        VoiceCallBridge.capture(this, intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/call_video_background")
            .setMethodCallHandler { call, result ->
                if (call.method != "setEffect") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val trackId = call.argument<String>("trackId")
                val effect = call.argument<String>("effect") ?: "off"
                val imageBytes = call.argument<ByteArray>("imageBytes")
                if (trackId.isNullOrBlank() || effect !in setOf("off", "blur", "white", "image")) {
                    result.error("invalid_argument", "Arka plan seçeneği geçersiz.", null)
                    return@setMethodCallHandler
                }
                try {
                    if (effect == "image" && (imageBytes == null || imageBytes.isEmpty())) {
                        throw IllegalArgumentException("Özel arka plan görseli seçilmedi.")
                    }
                    val existing = callVideoProcessors[trackId]
                    if (effect == "off") {
                        if (existing != null) {
                            existing.first.removeProcessor(existing.second)
                            existing.second.close()
                            callVideoProcessors.remove(trackId)
                        }
                    } else {
                        val pair = existing ?: run {
                            val track = FlutterWebRTCPlugin.sharedSingleton
                                ?.getLocalTrack(trackId) as? LocalVideoTrack
                                ?: throw IllegalStateException("Kamera izi bulunamadı.")
                            val processor = CallVideoBackgroundProcessor()
                            track.addProcessor(processor)
                            (track to processor).also { callVideoProcessors[trackId] = it }
                        }
                        pair.second.configure(effect, imageBytes)
                    }
                    result.success(true)
                } catch (error: Exception) {
                    result.error("video_effect_failed", error.message ?: "Arka plan değiştirilemedi.", null)
                }
            }
        CallRingtone.attach(this, flutterEngine)
        AudioFilesBridge.attach(this, flutterEngine)
        BrowserFilesBridge.attach(this, flutterEngine)
        // Internetsiz kullanim icin onceden indirme: mobil veride (olculu baglanti)
        // yalnizca kucuk ekler indirilir.
        // Android'in uygulamayi neden kapattigi (bellek, cokme, donma...). Ayarlarda
        // gosterilir; uygulama kendiliginden haber sayfasina dondugunde sebebi
        // telefonda gormek icin. Yalnizca bu uygulamanin kendi kayitlari okunur.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/diagnostics")
            .setMethodCallHandler { call, result ->
                if (call.method != "exitReasons") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                    result.success(emptyList<Map<String, Any>>())
                } else {
                    val manager = getSystemService(android.app.ActivityManager::class.java)
                    val rows = manager?.getHistoricalProcessExitReasons(packageName, 0, 8)
                        ?.map {
                            mapOf(
                                "reason" to it.reason,
                                "time" to it.timestamp,
                                "importance" to it.importance,
                                "pss" to it.pss,
                                "description" to (it.description ?: ""),
                            )
                        } ?: emptyList()
                    result.success(rows)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/network")
            .setMethodCallHandler { call, result ->
                if (call.method == "metered") {
                    val manager = getSystemService(android.net.ConnectivityManager::class.java)
                    result.success(manager?.isActiveNetworkMetered ?: true)
                } else {
                    result.notImplemented()
                }
            }
        MicrophoneSessionBridge.attach(this, flutterEngine)
        val voiceChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/voice_call")
        VoiceCallBridge.channel = voiceChannel
        voiceChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePending" -> result.success(VoiceCallBridge.consume())
                "requestBluetoothAudioPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                        checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                    } else if (bluetoothPermissionResult != null) {
                        result.error("busy", "Bluetooth izni isteği sürüyor.", null)
                    } else {
                        bluetoothPermissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                            bluetoothPermissionRequestCode
                        )
                    }
                }
                "audioOutputs" -> {
                    try {
                        result.success(audioOutputs())
                    } catch (_: SecurityException) {
                        result.error("permission_denied", "Bluetooth kulaklıkları görmek için Bluetooth izni gerekli.", null)
                    }
                }
                "selectAudioOutput" -> {
                    val id = call.argument<Int>("id")
                    if (id == null) {
                        result.error("invalid", "Ses çıkışı bulunamadı.", null)
                    } else {
                        try {
                            if (selectAudioOutput(id)) result.success(true)
                            else result.error("unavailable", "Bu ses çıkışı artık bağlı değil.", null)
                        } catch (_: SecurityException) {
                            result.error("permission_denied", "Ses çıkışını seçmek için Bluetooth izni gerekli.", null)
                        }
                    }
                }
                "disableIncoming" -> {
                    val manager=getSystemService(Context.NOTIFICATION_SERVICE)as android.app.NotificationManager
                    for(notification in manager.activeNotifications){
                        val incoming=if(Build.VERSION.SDK_INT>=26)(notification.notification.channelId=="incoming_calls" || notification.notification.channelId.startsWith("incoming_calls_v2_")) else notification.notification.category==android.app.Notification.CATEGORY_CALL
                        if(incoming)manager.cancel(notification.id)
                    }
                    getSharedPreferences("call_notifications",Context.MODE_PRIVATE).edit().clear().apply()
                    result.success(null)
                }
                "cancelIncoming" -> { call.argument<String>("id")?.let { (getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).cancel(VoiceCallBridge.notificationId(it)) };result.success(null) }
                "stop" -> {
                    if(call.argument<String>("id")==VoiceOngoingService.activeId) {
                        startService(android.content.Intent(this,VoiceOngoingService::class.java)
                            .setAction("stop").putExtra("callId",call.argument<String>("id")))
                    }
                    result.success(null)
                }
                "start", "connecting", "connected" -> {
                    val id=call.argument<String>("id")
                    val uid=com.google.firebase.auth.FirebaseAuth.getInstance().currentUser?.uid
                    if(id==null||!Regex("^[A-Za-z0-9]{20}$").matches(id)||uid==null){result.error("invalid","Arama bulunamadı.",null);return@setMethodCallHandler}
                    try {
                        val service=android.content.Intent(this,VoiceOngoingService::class.java).setAction(call.method)
                            .putExtra("callId",id).putExtra("uid",uid).putExtra("video",call.argument<Boolean>("video")?:false)
                        if(call.method=="connected"||call.method=="connecting"){
                            if(VoiceOngoingService.activeId!=id){result.error("not_active","Arama sona erdi.",null);return@setMethodCallHandler}
                            startService(service)
                        }else if(Build.VERSION.SDK_INT>=26)startForegroundService(service)else startService(service)
                        result.success(true)
                    }catch(_:Exception){result.error("blocked","Arka planda arama başlatılamadı. Bildirim ve mikrofon izinlerini kontrol et.",null)}
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/morse").setMethodCallHandler { call, result ->
            if (call.method == "play") {
                MorseVibration.play(this)
                result.success(null)
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/permissions").setMethodCallHandler { call, result ->
            fun granted(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
            when (call.method) {
                "abi" -> result.success(Build.SUPPORTED_ABIS.firstOrNull())
                "status" -> result.success(mapOf(
                    "camera" to granted(Manifest.permission.CAMERA),
                    "microphone" to granted(Manifest.permission.RECORD_AUDIO),
                    "notifications" to (getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).areNotificationsEnabled(),
                    "location" to (granted(Manifest.permission.ACCESS_COARSE_LOCATION) || granted(Manifest.permission.ACCESS_FINE_LOCATION))))
                "notificationSettings" -> {
                    val settingsIntent = if (Build.VERSION.SDK_INT >= 26) android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                    else android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName"))
                    startActivity(settingsIntent); result.success(null)
                }
                "batteryUnrestricted" -> result.success(
                    Build.VERSION.SDK_INT < 23 ||
                        (getSystemService(Context.POWER_SERVICE) as android.os.PowerManager)
                            .isIgnoringBatteryOptimizations(packageName))
                "requestBatteryUnrestricted" -> {
                    // Arkadasin uygulamasindaki yol: once dogrudan izin penceresi,
                    // olmazsa uygulama ayarlari.
                    val pkg = android.net.Uri.parse("package:$packageName")
                    try {
                        startActivity(android.content.Intent(
                            android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg))
                    } catch (_: Exception) {
                        startActivity(android.content.Intent(
                            android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
                    }
                    result.success(null)
                }
                "settings" -> { startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    android.net.Uri.parse("package:$packageName"))); result.success(null) }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/wakeup").setMethodCallHandler { call, result ->
            if (call.method == "fullScreenAllowed") {
                val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                result.success(Build.VERSION.SDK_INT < 34 || manager.canUseFullScreenIntent())
            } else if (call.method == "fullScreenSettings") {
                if (Build.VERSION.SDK_INT >= 34) startActivity(android.content.Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, android.net.Uri.parse("package:$packageName")))
                result.success(null)
            } else if (call.method == "stop") {
                stopService(android.content.Intent(this, WakeAlarmService::class.java)); result.success(null)
            } else if (call.method == "preview") {
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    result.error("denied", "Bildirim izni gerekli.", null)
                    return@setMethodCallHandler
                }
                val uid = com.google.firebase.auth.FirebaseAuth.getInstance().currentUser?.uid
                if (uid == null) result.error("signed_out", "Giriş gerekli.", null)
                else {
                    val alarm = android.content.Intent(this, WakeAlarmService::class.java)
                        .putExtra("uid", uid).putExtra("volume", call.argument<Number>("volume")?.toDouble() ?: 0.3)
                    try {
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(alarm) else startService(alarm)
                        result.success(null)
                    } catch (_: Exception) { result.error("blocked", "Ses başlatılamadı. Bildirim iznini kontrol et.", null) }
                }
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/reminders").setMethodCallHandler { call, result -> LocalReminders.handle(this,call,result) }
        videoParts = VideoParts(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/camera_light")
            .setMethodCallHandler { call, result ->
                if (call.method != "set") result.notImplemented()
                else {
                    val params = window.attributes
                    params.screenBrightness = if (call.argument<Boolean>("enabled") == true) 1f else -1f
                    window.attributes = params
                    result.success(null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/video_parts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "split" -> videoParts.split(call.argument<String>("path"),
                        call.argument<Number>("maxBytes")?.toLong() ?: 0L, result)
                    "shrink" -> videoParts.shrink(call.argument<String>("path"), result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app/location")
            .setMethodCallHandler { call, result ->
                if (call.method == "cancel") {
                    finishLocation(null, "cancelled")
                    result.success(null)
                } else if (call.method == "startService") {
                    // İzinsiz başlatılan konum servisi uygulamayı çökertir; önce bakılır.
                    if (!getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getBoolean("flutter.feature_access_location", true) ||
                        (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED &&
                            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED)) {
                        result.error("denied", "Konum izni yok.", null)
                    } else try {
                        val service = android.content.Intent(this, LocationShareService::class.java)
                            .putExtra("text", call.argument<String>("text"))
                            .putExtra("millis", call.argument<Number>("millis")?.toLong() ?: 0L)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(service) else startService(service)
                        ownsLocationService = true
                        result.success(null)
                    } catch (_: Exception) { result.error("start_failed", "Servis başlatılamadı.", null) }
                } else if (call.method == "stopService") {
                    stopService(android.content.Intent(this, LocationShareService::class.java))
                    result.success(null)
                } else if (call.method != "current") result.notImplemented()
                else if (!getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getBoolean("flutter.feature_access_location", true)) result.error("disabled", "Konum kullanımı uygulama ayarlarında kapalı.", null)
                else if (locationResult != null) result.error("busy", "Konum istegi suruyor", null)
                else {
                    locationResult = result
                    if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED) readLocation()
                    else requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION), 7101)
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            secureChannel
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // FLAG_SECURE: ekran goruntusunu ve son-kullanilanlar
                // onizlemesini engeller.
                "enable" -> {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                "disable" -> {
                    // Capture protection stays active on every application screen.
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

}
