package dev.scanner.qrscanner

import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.Looper
import android.os.ParcelFileDescriptor
import androidx.test.core.app.ApplicationProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], manifest = Config.NONE)
class AndroidShareInboxTest {
    private lateinit var directory: File
    private lateinit var context: Context
    private lateinit var source: File
    private var inbox: AndroidShareInbox? = null

    @Before
    fun setup() {
        val app = ApplicationProvider.getApplicationContext<Context>()
        directory = kotlin.io.path.createTempDirectory("share-inbox-test-").toFile()
        source = File(directory, "source.png").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        context = object : ContextWrapper(app) {
            override fun getCacheDir(): File = directory
            override fun checkUriPermission(uri: Uri, pid: Int, uid: Int, modeFlags: Int): Int =
                PackageManager.PERMISSION_GRANTED
        }
    }

    @After
    fun cleanup() {
        inbox?.close()
        directory.deleteRecursively()
    }

    private fun asset(file: File = source): AssetFileDescriptor =
        AssetFileDescriptor(
            ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY),
            0,
            AssetFileDescriptor.UNKNOWN_LENGTH,
        )

    private fun share(vararg names: String): Intent {
        val uris = ArrayList(names.map { Uri.parse("content://fixture/$it") })
        return Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE)
            .setType("image/png")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .apply {
                if (uris.size == 1) putExtra(Intent.EXTRA_STREAM, uris.single())
                else putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
    }

    private fun until(timeoutMs: Long = 5_000, check: () -> Boolean) {
        val end = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        while (System.nanoTime() < end) {
            shadowOf(Looper.getMainLooper()).idle()
            if (check()) return
            Thread.sleep(5)
        }
        fail("Timed out waiting for inbox state")
    }

    private class TestMessenger : BinaryMessenger {
        private var handler: BinaryMessenger.BinaryMessageHandler? = null
        private val codec = StandardMethodCodec.INSTANCE

        override fun send(channel: String, message: ByteBuffer?) = Unit
        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = Unit
        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            this.handler = handler
        }

        fun call(method: String, arguments: Any? = null, done: (Any?) -> Unit) {
            val input = codec.encodeMethodCall(MethodCall(method, arguments)).apply { flip() }
            checkNotNull(handler).onMessage(input) { reply ->
                done(codec.decodeEnvelope(checkNotNull(reply).apply { flip() }))
            }
        }
    }

    private fun call(messenger: TestMessenger, method: String, args: Any? = null): Any? {
        var value: Any? = null
        val done = AtomicBoolean(false)
        messenger.call(method, args) {
            value = it
            done.set(true)
        }
        until { done.get() }
        return value
    }

    @Suppress("UNCHECKED_CAST")
    private fun snapshot(messenger: TestMessenger): List<Map<String, String>> =
        call(messenger, "takeSharedImages") as List<Map<String, String>>

    private fun acknowledge(messenger: TestMessenger, ticket: Map<String, String>) {
        assertEquals(true, call(messenger, "acknowledgeShare", mapOf("eventKey" to ticket.getValue("eventKey"))))
    }

    @Test
    fun blockedProviderDoesNotBlockSnapshotOrAcknowledgement() {
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        val returned = CountDownLatch(1)
        val reader = AndroidShareInbox(providerTimeoutMillis = 2_000) { _, uri, _ ->
            if (uri.lastPathSegment == "blocked") {
                entered.countDown()
                // Deliberately ignore interruption to model a noncooperative provider.
                while (release.count > 0) {
                    try { release.await() } catch (_: InterruptedException) { }
                }
                returned.countDown()
            }
            asset()
        }
        inbox = reader
        val messenger = TestMessenger()
        val connection = reader.attach(context, messenger)
        try {
            reader.receive(context, share("ready"))
            var ready: Map<String, String>? = null
            until { ready = snapshot(messenger).singleOrNull(); ready?.containsKey("path") == true }
            reader.receive(context, share("blocked"))
            assertTrue(entered.await(2, TimeUnit.SECONDS))

            // This must complete before the stalled provider is released.
            assertEquals(ready, snapshot(messenger).single())
            acknowledge(messenger, checkNotNull(ready))
            assertFalse(File(checkNotNull(ready)["path"]!!).exists())

            var timeout: Map<String, String>? = null
            until { timeout = snapshot(messenger).singleOrNull(); timeout?.get("error") == "providerTimeout" }
            acknowledge(messenger, checkNotNull(timeout))
            release.countDown()
            assertTrue(returned.await(2, TimeUnit.SECONDS))
            until {
                File(directory, "scanner-shared-images").listFiles().orEmpty().isEmpty()
            }
            assertTrue(snapshot(messenger).isEmpty())
        } finally {
            release.countDown()
            reader.detach(connection)
        }
    }

    @Test
    fun oversizedCopyIsRejectedAndCleansPartial() {
        val big = File(directory, "large.png")
        java.io.RandomAccessFile(big, "rw").use { it.setLength(10L * 1024 * 1024 + 1) }
        val reader = AndroidShareInbox(providerTimeoutMillis = 10_000) { _, _, _ -> asset(big) }
        inbox = reader
        val messenger = TestMessenger()
        val connection = reader.attach(context, messenger)
        try {
            reader.receive(context, share("oversized"))
            var rejected: Map<String, String>? = null
            until { rejected = snapshot(messenger).singleOrNull(); rejected != null }
            assertEquals("imageTooLarge", rejected?.get("error"))
            assertTrue(File(directory, "scanner-shared-images").listFiles().orEmpty().isEmpty())
            acknowledge(messenger, checkNotNull(rejected))
        } finally {
            reader.detach(connection)
        }
    }

    @Test
    fun reservesCapacityAcrossConcurrentRequests() {
        val release = CountDownLatch(1)
        val reader = AndroidShareInbox(providerTimeoutMillis = 10_000) { _, _, _ ->
            release.await()
            asset()
        }
        inbox = reader
        val messenger = TestMessenger()
        val connection = reader.attach(context, messenger)
        try {
            reader.receive(context, share(*(1..10).map { "first-it-" + it }.toTypedArray()))
            reader.receive(context, share(*(1..10).map { "second-it-" + it }.toTypedArray()))
            var overflow: Map<String, String>? = null
            until { overflow = snapshot(messenger).singleOrNull(); overflow?.get("error") == "inboxFull" }
            acknowledge(messenger, checkNotNull(overflow))
            release.countDown()
            var results = emptyList<Map<String, String>>()
            until { results = snapshot(messenger); results.size == 10 }
            assertTrue(results.all { it.containsKey("path") })
            results.forEach { acknowledge(messenger, it) }
            assertTrue(snapshot(messenger).isEmpty())
        } finally {
            release.countDown()
            reader.detach(connection)
        }
    }
}
