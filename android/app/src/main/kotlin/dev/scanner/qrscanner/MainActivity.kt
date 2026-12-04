package dev.scanner.qrscanner

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var shareChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = AndroidShareInbox.attach(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        shareChannel?.let(AndroidShareInbox::detach)
        shareChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val launchedFromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !launchedFromHistory) {
            AndroidShareInbox.receive(applicationContext, intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        shareChannel?.let(AndroidShareInbox::activate)
        AndroidShareInbox.receive(applicationContext, intent)
    }

    override fun onResume() {
        super.onResume()
        shareChannel?.let(AndroidShareInbox::activate)
    }
}

private object AndroidShareInbox {
    private const val channelName = "dev.scanner.qrscanner/share"
    private const val stagingName = "scanner-shared-images"
    private const val imageLimit = 10
    private const val pendingLimit = 20
    private const val byteLimit = 10 * 1024 * 1024
    private const val maxAgeMs = 24 * 60 * 60 * 1000L
    private val mimeTypes = setOf("image/png", "image/jpeg", "image/heic", "image/heif", "image/*")

    // Staging, snapshots and acknowledgements share the same FIFO worker.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val pending = linkedMapOf<String, Ticket>()
    private val connections = linkedMapOf<MethodChannel, Any>()
    private var channel: MethodChannel? = null

    fun attach(context: Context, messenger: BinaryMessenger): MethodChannel {
        return MethodChannel(messenger, channelName).also { connection ->
            val owner = Any()
            connections[connection] = owner
            activate(connection)
            connection.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeSharedImages" -> {
                        if (channel !== connection) {
                            result.success(emptyList<Map<String, String>>())
                            return@setMethodCallHandler
                        }
                        worker.execute {
                            prune(context)
                            // A second Flutter engine can exist when another task shares an image.
                            val snapshot = pending.values
                                .filter { it.owner == null || it.owner === owner }
                                .map {
                                    it.owner = owner
                                    it.payload()
                                }
                            main.post { result.success(snapshot) }
                        }
                    }
                    "acknowledgeShare" -> {
                        val eventKey = (call.arguments as? Map<*, *>)?.get("eventKey") as? String
                        if (eventKey.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        worker.execute {
                            val ticket = pending[eventKey]
                            val file = ticket?.file
                            if (ticket?.owner !== owner) {
                                main.post { result.success(false) }
                            } else if (file != null && file.exists() && !file.delete()) {
                                main.post { result.error("cleanupFailed", null, null) }
                            } else {
                                val removed = pending.remove(eventKey) != null
                                main.post { result.success(removed) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun activate(connection: MethodChannel) {
        if (connections.containsKey(connection)) channel = connection
    }

    fun detach(connection: MethodChannel) {
        connection.setMethodCallHandler(null)
        val owner = connections.remove(connection) ?: return
        if (channel === connection) channel = connections.keys.lastOrNull()
        worker.execute {
            val unclaimed = pending.values.filter { it.owner === owner }
            for (ticket in unclaimed) ticket.owner = null
            if (unclaimed.isNotEmpty()) {
                main.post { channel?.invokeMethod("sharedImagesAvailable", null) }
            }
        }
    }

    fun receive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) return
        val request = Intent(intent)
        worker.execute {
            prune(context)
            try {
                if (request.type !in mimeTypes) throw Rejected("unsupportedImage")
                val uris = readUris(request)
                if (pending.size + uris.size > pendingLimit) throw Rejected("inboxFull")
                for (uri in uris) {
                    enqueue(stage(context, request.flags, uri))
                }
            } catch (error: Rejected) {
                reject(error.code)
            } catch (_: RuntimeException) {
                // An exported receiver can be sent an invalid Parcelable payload.
                reject("decodeFailed")
            }
            main.post { channel?.invokeMethod("sharedImagesAvailable", null) }
        }
    }

    @Suppress("DEPRECATION")
    private fun readUris(intent: Intent): List<Uri> {
        val extras: List<*> = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Parcelable>(Intent.EXTRA_STREAM))
            else -> intent.getParcelableArrayListExtra<Parcelable>(Intent.EXTRA_STREAM).orEmpty()
        }
        val clip = intent.clipData
        val count = if (extras.isNotEmpty()) extras.size else clip?.itemCount ?: 0
        if (count == 0) throw Rejected("decodeFailed")
        if (count > imageLimit || (intent.action == Intent.ACTION_SEND && count != 1)) {
            throw Rejected("tooManyImages")
        }
        val items: List<*> = if (extras.isNotEmpty()) extras else List(count) { clip?.getItemAt(it)?.uri }
        if (items.any { it !is Uri }) throw Rejected("unsupportedScheme")
        return items.filterIsInstance<Uri>().distinct()
    }

    private fun stage(context: Context, flags: Int, uri: Uri): Ticket {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT || uri.authority.isNullOrEmpty()) {
            return Ticket(error = "unsupportedScheme")
        }

        val readFlag = Intent.FLAG_GRANT_READ_URI_PERMISSION
        return try {
            if ((flags and readFlag) == 0 ||
                context.checkUriPermission(uri, Process.myPid(), Process.myUid(), readFlag) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                throw Rejected("expiredAccess")
            }
            Ticket(file = copyImage(context, uri))
        } catch (_: SecurityException) {
            Ticket(error = "expiredAccess")
        } catch (_: FileNotFoundException) {
            Ticket(error = "expiredAccess")
        } catch (error: Rejected) {
            Ticket(error = error.code)
        } catch (_: IOException) {
            Ticket(error = "decodeFailed")
        } catch (_: IllegalArgumentException) {
            Ticket(error = "decodeFailed")
        }
    }

    private fun copyImage(context: Context, uri: Uri): File {
        val directory = File(context.cacheDir, stagingName)
        if (!directory.isDirectory && !directory.mkdir()) throw IOException("Unable to open image staging.")
        var destination: File? = null
        var complete = false
        try {
            val input = context.contentResolver.openInputStream(uri) ?: throw Rejected("expiredAccess")
            input.use { source ->
                val staged = File.createTempFile("share-", ".img", directory)
                destination = staged
                staged.outputStream().use { output ->
                    val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                    var bytes = 0
                    while (true) {
                        val count = source.read(buffer)
                        if (count < 0) break
                        if (count == 0) throw Rejected("decodeFailed")
                        bytes += count
                        if (bytes > byteLimit) throw Rejected("imageTooLarge")
                        output.write(buffer, 0, count)
                    }
                    if (bytes == 0) throw Rejected("decodeFailed")
                }
            }
            complete = true
            return checkNotNull(destination)
        } finally {
            if (!complete) destination?.delete()
        }
    }

    private fun reject(code: String) {
        if (pending.size < pendingLimit) {
            enqueue(Ticket(error = code))
        } else if (pending.values.none { it.error == "inboxFull" }) {
            enqueue(Ticket(error = "inboxFull"))
        }
    }

    private fun enqueue(ticket: Ticket) {
        pending[ticket.eventKey] = ticket
    }

    private fun prune(context: Context) {
        val cutoff = System.currentTimeMillis() - maxAgeMs
        val expired = pending.values.filter { it.createdAt < cutoff }
        for (ticket in expired) {
            ticket.file?.delete()
            pending.remove(ticket.eventKey)
        }
        val directory = File(context.cacheDir, stagingName)
        for (file in directory.listFiles().orEmpty()) {
            if (file.name.startsWith("share-") && file.extension == "img" && file.lastModified() < cutoff) {
                file.delete()
            }
        }
    }

    private class Rejected(val code: String) : Exception()

    private data class Ticket(val file: File? = null, val error: String? = null) {
        val eventKey: String = UUID.randomUUID().toString()
        val createdAt: Long = System.currentTimeMillis()
        var owner: Any? = null

        fun payload(): Map<String, String> = when {
            file != null -> mapOf("eventKey" to eventKey, "path" to file.absolutePath)
            else -> mapOf("eventKey" to eventKey, "error" to checkNotNull(error))
        }
    }
}
