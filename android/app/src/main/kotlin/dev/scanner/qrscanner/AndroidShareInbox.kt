package dev.scanner.qrscanner

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.os.Process
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.FutureTask
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.Semaphore
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

internal class AndroidShareInbox(
    private val providerTimeoutMillis: Long = 15_000L,
    private val openAsset: (Context, Uri, CancellationSignal) -> AssetFileDescriptor? =
        { context, uri, signal ->
            context.contentResolver.openAssetFileDescriptor(uri, "r", signal)
        },
) : AutoCloseable {
    private companion object {
        const val channelName = "dev.scanner.qrscanner/share"
        const val stagingName = "scanner-shared-images"
        const val imageLimit = 10
        const val pendingLimit = 20
        const val byteLimit = 10 * 1024 * 1024
        const val maxAgeMs = 24 * 60 * 60 * 1000L
        val mimeTypes = setOf("image/png", "image/jpeg", "image/heic", "image/heif", "image/*")
    }

    init {
        require(providerTimeoutMillis > 0)
    }

    // Owns pending tickets, reservations and acknowledgements.
    // Never performs content-provider I/O directly.
    private val worker = Executors.newSingleThreadExecutor()

    private fun boundedPool(threads: Int) = ThreadPoolExecutor(
        threads,
        threads,
        0L,
        TimeUnit.MILLISECONDS,
        ArrayBlockingQueue<Runnable>(pendingLimit),
        ThreadPoolExecutor.AbortPolicy(),
    )

    private val providerWorker = boundedPool(2)
    private val closeWorker = boundedPool(2)
    private val cancellationWorker = boundedPool(2)

    private val deadlines = ScheduledThreadPoolExecutor(1).apply {
        removeOnCancelPolicy = true
    }

    private val admission = Semaphore(pendingLimit)
    private val overflowScheduled = AtomicBoolean(false)
    // Accessed only by the queue worker.
    private var inFlight = 0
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
        if (
            intent.action != Intent.ACTION_SEND &&
            intent.action != Intent.ACTION_SEND_MULTIPLE
        ) return

        if (!admission.tryAcquire()) {
            if (overflowScheduled.compareAndSet(false, true)) {
                worker.execute {
                    try {
                        reject("inboxFull")
                        notifyAvailable()
                    } finally {
                        overflowScheduled.set(false)
                    }
                }
            }
            return
        }

        val request = Intent(intent)

        worker.execute {
            try {
                prune(context)
                if (request.type !in mimeTypes) throw Rejected("unsupportedImage")
                val uris = readUris(request)

                // Reserve one ticket for an overflow notification.
                if (pending.size + inFlight + uris.size > pendingLimit - 1) {
                    throw Rejected("inboxFull")
                }

                inFlight += uris.size
                for (uri in uris) {
                    submitProviderRead(context, request.flags, uri)
                }
            } catch (error: Rejected) {
                reject(error.code)
            } catch (_: RuntimeException) {
                reject("decodeFailed")
            } finally {
                admission.release()
                notifyAvailable()
            }
        }
    }

    private fun notifyAvailable() {
        main.post {
            channel?.invokeMethod("sharedImagesAvailable", null)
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

    private fun submitProviderRead(
        context: Context,
        flags: Int,
        uri: Uri,
    ) {
        val finished = AtomicBoolean(false)
        val signal = CancellationSignal()
        val activeAsset = AtomicReference<AssetFileDescriptor?>(null)
        val destination = AtomicReference<File?>(null)
        val timer = AtomicReference<ScheduledFuture<*>?>(null)

        fun finish(ticket: Ticket): Boolean {
            if (!finished.compareAndSet(false, true)) {
                ticket.file?.delete()
                return false
            }

            timer.get()?.cancel(false)

            worker.execute {
                inFlight--
                enqueue(ticket)
                notifyAvailable()
            }

            return true
        }

        val task = FutureTask<Unit> {
            try {
                val ticket = stage(
                    context,
                    flags,
                    uri,
                    signal,
                    activeAsset,
                    destination,
                    finished,
                )
                finish(ticket)
            } catch (_: Exception) {
                finish(Ticket(error = "decodeFailed"))
            }
        }

        val deadline = deadlines.schedule({
            if (finish(Ticket(error = "providerTimeout"))) {
                task.cancel(true)
                providerWorker.remove(task)
                destination.get()?.delete()

                try {
                    closeWorker.execute {
                        runCatching {
                            activeAsset.getAndSet(null)?.close()
                        }
                    }
                } catch (_: RejectedExecutionException) {
                    // The timed-out result has already been delivered.
                }

                try {
                    cancellationWorker.execute {
                        runCatching { signal.cancel() }
                    }
                } catch (_: RejectedExecutionException) {
                    // Keep cancellation work bounded.
                }
            }
        }, providerTimeoutMillis, TimeUnit.MILLISECONDS)

        timer.set(deadline)

        try {
            providerWorker.execute(task)
        } catch (_: RejectedExecutionException) {
            task.cancel(false)
            finish(Ticket(error = "inboxFull"))
        }
    }

    private fun stage(
        context: Context,
        flags: Int,
        uri: Uri,
        signal: CancellationSignal,
        activeAsset: AtomicReference<AssetFileDescriptor?>,
        destination: AtomicReference<File?>,
        finished: AtomicBoolean,
    ): Ticket {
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

            Ticket(file = copyImage(context, uri, signal, activeAsset, destination, finished))
        } catch (_: SecurityException) {
            Ticket(error = "expiredAccess")
        } catch (_: FileNotFoundException) {
            Ticket(error = "expiredAccess")
        } catch (error: Rejected) {
            Ticket(error = error.code)
        } catch (_: IOException) {
            Ticket(error = "decodeFailed")
        } catch (_: RuntimeException) {
            Ticket(error = "decodeFailed")
        }
    }

    private fun copyImage(
        context: Context,
        uri: Uri,
        signal: CancellationSignal,
        activeAsset: AtomicReference<AssetFileDescriptor?>,
        destination: AtomicReference<File?>,
        finished: AtomicBoolean,
    ): File {
        val directory = File(context.cacheDir, stagingName)
        if (!directory.isDirectory && !directory.mkdir() && !directory.isDirectory) {
            throw IOException("Unable to open image staging.")
        }

        val staged = File.createTempFile("share-", ".img", directory)
        destination.set(staged)
        var complete = false
        try {
            if (finished.get()) throw Rejected("providerTimeout")
            signal.throwIfCanceled()
            val asset = openAsset(context, uri, signal)
                ?: throw Rejected("expiredAccess")
            activeAsset.set(asset)
            try {
                asset.use { descriptor ->
                    if (finished.get()) throw Rejected("providerTimeout")
                    if (descriptor.length > byteLimit) throw Rejected("imageTooLarge")
                    descriptor.createInputStream().use { source ->
                        staged.outputStream().use { output ->
                            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                            var bytes = 0
                            while (true) {
                                if (finished.get()) throw Rejected("providerTimeout")
                                signal.throwIfCanceled()
                                val remaining = byteLimit - bytes + 1
                                val count = source.read(buffer, 0, minOf(buffer.size, remaining))
                                if (finished.get()) throw Rejected("providerTimeout")
                                if (count < 0) break
                                if (count == 0) throw Rejected("decodeFailed")
                                bytes += count
                                if (bytes > byteLimit) throw Rejected("imageTooLarge")
                                output.write(buffer, 0, count)
                            }
                            if (bytes == 0) throw Rejected("decodeFailed")
                        }
                    }
                }
            } finally {
                activeAsset.compareAndSet(asset, null)
            }

            if (finished.get()) throw Rejected("providerTimeout")
            complete = true
            return staged
        } finally {
            if (!complete) staged.delete()
        }
    }

    private fun reject(code: String) {
        if (pending.size + inFlight < pendingLimit && pending.values.none { it.error == code }) {
            enqueue(Ticket(error = code))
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

    // The process-wide production instance lives for the application lifetime.
    // Isolated test instances can release their executors deterministically.
    override fun close() {
        deadlines.shutdownNow()
        providerWorker.shutdownNow()
        cancellationWorker.shutdownNow()
        closeWorker.shutdownNow()
        providerWorker.awaitTermination(5, TimeUnit.SECONDS)
        deadlines.awaitTermination(5, TimeUnit.SECONDS)
        worker.shutdownNow()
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
