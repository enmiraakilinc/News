package com.melek.stargaleri

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import java.util.concurrent.Executor

object BrowserProxyBridge {
    fun attach(activity: FlutterActivity, engine: FlutterEngine) {
        val mainExecutor = Executor { command -> activity.runOnUiThread(command) }
        MethodChannel(engine.dartExecutor.binaryMessenger, "app/browser_proxy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apply" -> {
                        val profile = call.argument<String>("profile") ?: "remote"
                        val type = call.argument<String>("type")?.lowercase() ?: "http"
                        val host = call.argument<String>("host")?.trim().orEmpty()
                        val port = call.argument<Int>("port") ?: 0
                        if (profile !in setOf("local", "remote") ||
                            type !in setOf("http", "socks") ||
                            !host.matches(Regex("^[A-Za-z0-9.-]{1,253}$")) ||
                            host.startsWith(".") || host.endsWith(".") ||
                            port !in 1..65535
                        ) {
                            result.error("invalid_proxy", "Proxy profili, adresi veya portu geçersiz.", null)
                            return@setMethodCallHandler
                        }
                        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
                            result.error("unsupported", "Bu WebView sürümü proxy yönlendirmesini desteklemiyor.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val scheme = if (type == "socks") "socks" else "http"
                            val config = ProxyConfig.Builder()
                                .addProxyRule("$scheme://$host:$port")
                                .build()
                            ProxyController.getInstance().setProxyOverride(config, mainExecutor) {
                                result.success(true)
                            }
                        } catch (error: Exception) {
                            result.error("proxy_failed", error.message ?: "Proxy uygulanamadı.", null)
                        }
                    }
                    "clear" -> {
                        try {
                            if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
                                result.success(null)
                            } else {
                                ProxyController.getInstance().clearProxyOverride(mainExecutor) {
                                    result.success(null)
                                }
                            }
                        } catch (error: Exception) {
                            result.error("proxy_clear_failed", error.message ?: "Proxy kapatılamadı.", null)
                        }
                    }
                    "openAmnezia" -> {
                        try {
                            val packages = listOf("org.amnezia.vpn", "org.amnezia.vpn.client")
                            val launch = packages.firstNotNullOfOrNull { packageName ->
                                activity.packageManager.getLaunchIntentForPackage(packageName)
                            }
                            if (launch == null) {
                                result.success(false)
                            } else {
                                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                activity.startActivity(launch)
                                result.success(true)
                            }
                        } catch (error: Exception) {
                            result.error("vpn_launch_failed", error.message ?: "VPN uygulaması açılamadı.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
