# TrustPinReactNative.start reads okhttp3.OkHttp.VERSION by reflection to refuse
# an OkHttp older than 4.12.0. Keep the field when the app shrinks its code, or
# the check cannot read the version and start fails closed.
-keepclassmembers class okhttp3.OkHttp {
    public static final java.lang.String VERSION;
}
