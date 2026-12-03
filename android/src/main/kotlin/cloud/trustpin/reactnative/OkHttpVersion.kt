package cloud.trustpin.reactnative

/**
 * The OkHttp version this package requires at run time: 4.12.0 or later, the
 * versions the native OkHttp adapter is verified on.
 *
 * The Gradle build raises OkHttp to 4.12.0 through the OkHttp BOM, but an app
 * can still hold it lower with `strictly`, `force` or an exclusion. The check
 * reads the version of the OkHttp actually loaded and fails closed: a version
 * that is lower, a pre-release of 4.12.0, or one that cannot be read is
 * refused.
 */
internal object OkHttpVersion {

    const val MINIMUM = "4.12.0"

    private val MINIMUM_PARTS = listOf(4, 12, 0)

    private val VERSION = Regex("""^(\d+)\.(\d+)(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?$""")

    /**
     * The `okhttp3.OkHttp.VERSION` of the loaded OkHttp. Read by reflection:
     * in OkHttp 4.x the field is a compile-time constant, which a direct
     * reference would inline as the version this module was compiled against.
     * `null` when it cannot be read.
     */
    fun runtimeVersion(): String? = try {
        Class.forName("okhttp3.OkHttp").getField("VERSION").get(null) as? String
    } catch (e: ReflectiveOperationException) {
        null
    } catch (e: LinkageError) {
        null
    } catch (e: SecurityException) {
        null
    }

    fun isSupported(version: String?): Boolean {
        val match = version?.trim()?.let { VERSION.matchEntire(it) } ?: return false
        val (major, minor, patch, preRelease) = match.destructured
        val parts = listOf(major.toInt(), minor.toInt(), patch.ifEmpty { "0" }.toInt())
        for (i in parts.indices) {
            if (parts[i] != MINIMUM_PARTS[i]) return parts[i] > MINIMUM_PARTS[i]
        }
        // Exactly 4.12.0: a pre-release of it comes before the release.
        return preRelease.isEmpty()
    }

    /** Throws [IllegalStateException] naming [version] and the fix when it is not supported. */
    fun requireSupported(version: String?) {
        check(isSupported(version)) { message(version) }
    }

    fun message(version: String?): String =
        "@trustpin/react-native requires OkHttp $MINIMUM or later " +
            "(com.squareup.okhttp3:okhttp), but this app runs OkHttp ${version ?: "of an unknown version"}. " +
            "Remove the strictly, force or exclusion that holds OkHttp below $MINIMUM, or add " +
            "implementation(platform(\"com.squareup.okhttp3:okhttp-bom:$MINIMUM\")) to the app's " +
            "build.gradle. TrustPin has not started, and React Native's network clients refuse " +
            "every request until this is fixed."
}
