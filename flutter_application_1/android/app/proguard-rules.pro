# WebRTC invokes Java from native JNI; these entry points are not visible to R8.
-keep class org.webrtc.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }

# Zamanlanmis bildirimler Gson ile saklanir; R8 tur bilgisini silmesin.
-keepattributes Signature
-keep class com.dexterous.** { *; }
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken
