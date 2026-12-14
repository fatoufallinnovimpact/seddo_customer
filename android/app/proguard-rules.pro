# Flutter wrapper & plugins (including Pigeon codecs & SharedPreferences)
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Application classes (MainActivity & LiveUpdateNotificationManager)
-keep class com.seddo.customer.** { *; }

# AndroidX DataStore / Preferences / Kotlin Metadata (required by shared_preferences_android)
-keep class androidx.datastore.** { *; }
-keep class androidx.preference.** { *; }
-keep class kotlin.Metadata { *; }

# Third-party Flutter plugins used by Seddo
-keep class com.baseflow.** { *; }
-keep class dev.fluttercommunity.** { *; }
-keep class com.llfbandit.** { *; }
-keep class com.tundralabs.** { *; }
-keep class co.quis.** { *; }
-keep class com.mr.flutter.** { *; }

# flutter_local_notifications (GSON / scheduled notifications)
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken

# Firebase & Google Play Services / Maps
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**
-dontwarn com.google.firebase.**

# OkHttp / Socket.IO / Network
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# Keep native methods & Parcelables
-keepclasseswithmembernames class * {
    native <methods>;
}
-keepclassmembers class * implements android.os.Parcelable {
    public static final ** CREATOR;
}
