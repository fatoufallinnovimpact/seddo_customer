# Code de l'app
-keep class com.seddo.customer.** { *; }

# Plugins qui avaient pose probleme au lancement
-keep class io.flutter.plugins.** { *; }
-keep class com.baseflow.** { *; }

# flutter_local_notifications (Gson)
-keep class com.dexterous.** { *; }
-keepattributes Signature, *Annotation*
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# Avertissements
-dontwarn io.flutter.embedding.**
-dontwarn com.google.android.gms.**
-dontwarn com.google.firebase.**
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# Appels JNI (shared_preferences) : noms a conserver
-keep class kotlin.coroutines.** { *; }
-keep class com.github.dart_lang.jni.** { *; }

# Kotlin et coroutines : appeles par leur nom via JNI
-keep class kotlin.** { *; }
-keep class kotlinx.coroutines.** { *; }
