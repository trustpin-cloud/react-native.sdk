package cloud.trustpin.reactnative

import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TrustPinOkHttpVersionTest {

    @Test
    fun rejectsBelow4_12() {
        listOf("4.9.2", "4.9.3", "4.11.0", "4.11.99", "3.14.9", "4.12.0-RC1", "4.12.0-alpha.1", "4").forEach {
            assertFalse(OkHttpVersion.isSupported(it), "$it must be refused")
        }
    }

    @Test
    fun rejectsUnreadableVersions() {
        // Fail closed: a version that cannot be read is not a supported version.
        listOf(null, "", "unknown", "x.y.z", "4.", ".12.0", "4..12").forEach {
            assertFalse(OkHttpVersion.isSupported(it), "${it ?: "null"} must be refused")
        }
    }

    @Test
    fun accepts4_12() {
        listOf("4.12.0", "4.12.1", "4.13.0", "4.12").forEach {
            assertTrue(OkHttpVersion.isSupported(it), "$it must be accepted")
        }
    }

    @Test
    fun accepts5x() {
        listOf("5.0.0", "5.3.2", "5.5.1", "5.0.0-alpha.14", "6.0.0").forEach {
            assertTrue(OkHttpVersion.isSupported(it), "$it must be accepted")
        }
    }

    @Test
    fun requireSupportedNamesTheVersionAndTheFix() {
        val error = assertFailsWith<IllegalStateException> { OkHttpVersion.requireSupported("4.9.2") }
        val message = error.message.orEmpty()
        assertContains(message, "4.9.2")
        assertContains(message, "4.12.0")
        assertContains(message, "okhttp")

        assertFailsWith<IllegalStateException> { OkHttpVersion.requireSupported(null) }
        OkHttpVersion.requireSupported("4.12.0")
        OkHttpVersion.requireSupported("5.3.2")
    }

    @Test
    fun runtimeVersionIsReadFromTheClasspathNotInlined() {
        // The unit-test classpath carries OkHttp from the BOM: 4.12.0 or later.
        val version = OkHttpVersion.runtimeVersion()
        assertTrue(OkHttpVersion.isSupported(version), "runtime OkHttp $version")
    }
}
