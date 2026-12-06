package com.melek.stargaleri

import android.content.ClipData
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.Settings
import android.webkit.CookieManager
import android.webkit.WebView
import android.view.View
import android.view.ViewGroup
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

object BrowserFilesBridge {
    private val pdfExecutor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "browser-pdf-renderer").apply { isDaemon = true }
    }

    fun attach(activity: FlutterActivity, engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app/browser_files")
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "share" -> share(activity, call.argument<String>("path"), result)
                    "installApk" -> installApk(activity, call.argument<String>("path"), result)
                    "pdfPageCount", "renderPdfPage" -> renderPdf(activity, call, result)
                    "installDownloadListener" -> {
                        val webView = findWebView(activity.window.decorView)
                        if (webView == null) {
                            result.success(false)
                        } else {
                            webView.setDownloadListener { url, userAgent, contentDisposition, mimeType, contentLength ->
                                val cookie = runCatching {
                                    CookieManager.getInstance().getCookie(url).orEmpty()
                                }.getOrDefault("")
                                channel.invokeMethod("onDownloadStart", mapOf(
                                    "url" to url,
                                    "userAgent" to userAgent.orEmpty(),
                                    "contentDisposition" to contentDisposition.orEmpty(),
                                    "mimeType" to mimeType.orEmpty(),
                                    "contentLength" to contentLength,
                                    "cookie" to cookie,
                                ))
                            }
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun findWebView(view: View): WebView? {
        if (view is WebView) return view
        if (view is ViewGroup) {
            for (index in 0 until view.childCount) {
                val found = findWebView(view.getChildAt(index))
                if (found != null) return found
            }
        }
        return null
    }

    private fun browserFile(activity: FlutterActivity, path: String?): File {
        val file = File(path ?: "").canonicalFile
        val root = activity.filesDir.canonicalFile
        val relative = file.relativeToOrNull(root)?.path?.replace('\\', '/') ?: ""
        require(file.isFile && file.length() > 0L &&
            relative.startsWith("browser_downloads/") &&
            file.length() <= 200L * 1024 * 1024) { "Dosya uygulamanın tarayıcı klasöründe bulunamadı." }
        return file
    }

    private fun fileUri(activity: FlutterActivity, file: File): Uri =
        FileProvider.getUriForFile(
            activity,
            activity.packageName + ".fileProvider.com.crazecoder.openfile",
            file
        )

    private fun share(activity: FlutterActivity, path: String?, result: MethodChannel.Result) {
        try {
            val file = browserFile(activity, path)
            val uri = fileUri(activity, file)
            val send = Intent(Intent.ACTION_SEND).setType(mimeType(file))
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.clipData = ClipData.newRawUri(file.name, uri)
            activity.startActivity(Intent.createChooser(send, "Dosyayı dışa aktar"))
            result.success(null)
        } catch (error: Exception) {
            result.error("unavailable", error.message ?: "Dosya dışa aktarılamadı.", null)
        }
    }

    private fun installApk(activity: FlutterActivity, path: String?, result: MethodChannel.Result) {
        try {
            val file = browserFile(activity, path)
            require(file.extension.equals("apk", ignoreCase = true)) { "Bu dosya APK değil." }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !activity.packageManager.canRequestPackageInstalls()) {
                val settings = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                )
                activity.startActivity(settings)
                result.error(
                    "install_permission",
                    "Bu uygulama için APK yükleme iznini açıp dosyayı tarayıcıdan yeniden indirerek tekrar deneyin.",
                    null
                )
                return
            }
            val uri = fileUri(activity, file)
            val install = Intent(Intent.ACTION_INSTALL_PACKAGE)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .putExtra(Intent.EXTRA_RETURN_RESULT, true)
            activity.startActivity(install)
            result.success(null)
        } catch (error: Exception) {
            result.error("install_failed", error.message ?: "APK yükleyicisi açılamadı.", null)
        }
    }

    private fun renderPdf(
        activity: FlutterActivity,
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result
    ) {
        val path = call.argument<String>("path")
        val pageIndex = call.argument<Int>("page") ?: 0
        pdfExecutor.execute {
            try {
                val file = browserFile(activity, path)
                require(file.extension.equals("pdf", ignoreCase = true)) { "Dosya PDF değil." }
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
                    PdfRenderer(descriptor).use { renderer ->
                        if (call.method == "pdfPageCount") {
                            activity.runOnUiThread { result.success(renderer.pageCount) }
                        } else {
                            require(pageIndex in 0 until renderer.pageCount) { "PDF sayfası bulunamadı." }
                            renderer.openPage(pageIndex).use { page ->
                                val targetWidth = 1440
                                val scale = targetWidth.toFloat() / page.width.toFloat()
                                val targetHeight = (page.height * scale).toInt().coerceAtLeast(1)
                                val bitmap = Bitmap.createBitmap(
                                    targetWidth,
                                    targetHeight,
                                    Bitmap.Config.ARGB_8888
                                )
                                bitmap.eraseColor(Color.WHITE)
                                val matrix = Matrix().apply { setScale(scale, scale) }
                                page.render(bitmap, Rect(0, 0, targetWidth, targetHeight), matrix,
                                    PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val bytes = ByteArrayOutputStream().use { output ->
                                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
                                    bitmap.recycle()
                                    output.toByteArray()
                                }
                                activity.runOnUiThread { result.success(bytes) }
                            }
                        }
                    }
                }
            } catch (error: Exception) {
                activity.runOnUiThread {
                    result.error("pdf_unavailable", error.message ?: "PDF açılamadı.", null)
                }
            }
        }
    }

    private fun mimeType(file: File): String = when (file.extension.lowercase()) {
        "apk" -> "application/vnd.android.package-archive"
        "pdf" -> "application/pdf"
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "gif" -> "image/gif"
        "webp" -> "image/webp"
        "svg" -> "image/svg+xml"
        "mp4", "m4v" -> "video/mp4"
        "mkv" -> "video/x-matroska"
        "webm" -> "video/webm"
        "mp3" -> "audio/mpeg"
        "m4a" -> "audio/mp4"
        "wav" -> "audio/wav"
        "ogg" -> "audio/ogg"
        "zip" -> "application/zip"
        "json", "jsonl" -> "application/json"
        "xml" -> "application/xml"
        "html", "htm" -> "text/html"
        "css" -> "text/css"
        "csv", "tsv", "txt", "md", "markdown", "log", "yaml", "yml",
        "toml", "ini", "cfg", "conf", "env", "properties", "sql" -> "text/plain"
        else -> "application/octet-stream"
    }
}
