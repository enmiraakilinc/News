package com.melek.stargaleri

import android.content.Context
import android.util.Base64
import org.json.JSONArray
import java.io.ByteArrayInputStream
import java.io.ObjectInputStream
import java.io.ObjectStreamClass

/**
 * Flutter ayar deposunu (FlutterSharedPreferences) okunur halde tutar.
 *
 * shared_preferences eklentisi, Android tarafinin yazdigi "kume" (StringSet)
 * degerlerini eski liste bicimine cevirir. Kume tek elemanliysa Kotlin bunu
 * Collections$SingletonList yapar; eklentinin guvenlik filtresi bu turu
 * reddettigi icin sonraki her okumada TUM ayarlar okunamaz (PIN, sayac,
 * bildirim anahtarlari, aramalar...). Bu onarim Flutter baslamadan calisir:
 * kume ve eski bicimli listeleri eklentinin JSON liste bicimine cevirir,
 * okunamayani yalnizca o anahtar olarak kaldirir. Diger ayarlara dokunmaz.
 */
object FlutterPrefsRepair {
    const val FILE = "FlutterSharedPreferences"
    private const val LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"
    private const val JSON_LIST_PREFIX = "$LIST_PREFIX!"
    private val allowed = setOf(
        "java.util.ArrayList",
        "java.util.Arrays\$ArrayList",
        "java.util.Collections\$SingletonList",
        "java.util.Collections\$EmptyList",
        "java.util.Collections\$UnmodifiableRandomAccessList",
        "java.util.Collections\$UnmodifiableList",
        "java.util.Collections\$UnmodifiableCollection",
        "kotlin.collections.EmptyList",
        "java.lang.String",
        "[Ljava.lang.String;",
    )

    /** Onarilan anahtar sayisini dondurur. */
    @JvmStatic
    fun repair(context: Context): Int = try {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        var changed = 0
        for ((key, value) in prefs.all) {
            if (!key.startsWith("flutter.") || value == null) continue
            val fixed: String? = when {
                value is Set<*> -> json(value.map { it.toString() })
                value is String && value.startsWith(LIST_PREFIX) &&
                    !value.startsWith(JSON_LIST_PREFIX) -> {
                    val list = decode(value.substring(LIST_PREFIX.length))
                    if (list == null) { editor.remove(key); changed++; null } else json(list)
                }
                else -> null
            }
            if (fixed != null) { editor.putString(key, fixed); changed++ }
        }
        if (changed > 0) editor.commit()
        changed
    } catch (_: Throwable) { 0 }

    /** Eklentinin Dart tarafinin okudugu bicim: onek + JSON dizi. */
    fun json(list: List<String>): String = JSON_LIST_PREFIX + JSONArray(list).toString()

    fun decode(encoded: String): List<String>? = try {
        val stream = object : ObjectInputStream(ByteArrayInputStream(Base64.decode(encoded, 0))) {
            override fun resolveClass(desc: ObjectStreamClass?): Class<*>? {
                if (desc?.name !in allowed) throw ClassNotFoundException(desc?.name)
                return super.resolveClass(desc)
            }
        }
        (stream.readObject() as? List<*>)?.map { it as String }
    } catch (_: Throwable) { null }
}
