package dev.scanner.qrscanner

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.Parcelable
import android.os.PersistableBundle
import android.os.Process
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.net.URI
import java.net.URISyntaxException
import java.security.KeyStore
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
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

private val androidShareInbox by lazy { AndroidShareInbox() }

private class AndroidLeaseStore(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "scanner-lease"))
    private val alias = "dev.scanner.qrscanner.lease.v1"
    private val fields = setOf("schemaVersion", "store", "verifiedAtMs", "paidThroughMs", "lastObservedMs")
    private val clockToleranceMs = 5 * 60 * 1000L
    private val maxTimeMs = 253402300799999L
    private val nonceBytes = 12
    private val maxBytes = 4096L

    fun handle(call: io.flutter.plugin.common.MethodCall, reply: MethodChannel.Result) {
        try {
            when (call.method) {
                "readLease" -> reply.success(read())
                "writeLease" -> {
                    write(validate(call.arguments as? Map<*, *> ?: emptyMap<String, Any>(), true))
                    reply.success(null)
                }
                "clearLease" -> {
                    val keys = keyStore()
                    keys.deleteEntry(alias)
                    file.delete()
                    reply.success(null)
                }
                else -> reply.notImplemented()
            }
        } catch (_: Exception) {
            reply.error("leaseUnavailable", null, null)
        }
    }

    private fun keyStore(): KeyStore =
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun encryptionKey(): SecretKey {
        val current = keyStore().getKey(alias, null)
        if (current is SecretKey) return current
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun validate(input: Map<*, *>, checkClock: Boolean): Map<String, Any> {
        require(input.keys == fields && input["store"] == "google")
        fun number(name: String): Long = when (val value = input[name]) {
            is Int -> value.toLong()
            is Long -> value
            else -> throw IllegalArgumentException("Invalid lease.")
        }
        val version = number("schemaVersion")
        val verified = number("verifiedAtMs")
        val paidThrough = number("paidThroughMs")
        val observed = number("lastObservedMs")
        require(version == 1L && verified > 0 && paidThrough > verified && paidThrough <= maxTimeMs)
        require(observed in verified..maxTimeMs)
        if (checkClock) require(observed <= System.currentTimeMillis() + clockToleranceMs)
        return mapOf(
            "schemaVersion" to 1,
            "store" to "google",
            "verifiedAtMs" to verified,
            "paidThroughMs" to paidThrough,
            "lastObservedMs" to observed,
        )
    }

    private fun write(lease: Map<String, Any>) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, encryptionKey())
        require(cipher.iv.size == nonceBytes)
        val encrypted = cipher.iv + cipher.doFinal(JSONObject(lease).toString().toByteArray(Charsets.UTF_8))
        require(encrypted.size.toLong() <= maxBytes)
        val stream = file.startWrite()
        try {
            stream.write(encrypted)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    private fun read(): Map<String, Any>? {
        val encrypted = try {
            file.openRead().use { input ->
                require(input.channel.size() in (nonceBytes + 17L)..maxBytes)
                input.readBytes()
            }
        } catch (_: FileNotFoundException) {
            return null
        }
        val key = keyStore().getKey(alias, null) as? SecretKey ?: return null
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, encrypted, 0, nonceBytes))
        val payload = cipher.doFinal(encrypted, nonceBytes, encrypted.size - nonceBytes)
        val json = JSONObject(payload.toString(Charsets.UTF_8))
        val content = json.keys().asSequence().associateWith { json.get(it) }
        return validate(content, false)
    }
}


class MainActivity : FlutterActivity() {
    private var shareChannel: MethodChannel? = null
    private var actionsChannel: MethodChannel? = null
    private var storageChannel: MethodChannel? = null
    private var leaseChannel: MethodChannel? = null
    private var pendingWifiReply: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = androidShareInbox.attach(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        actionsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.scanner.qrscanner/actions",
        ).also { it.setMethodCallHandler(::performAction) }
        storageChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.scanner.qrscanner/storage",
        ).also { channel ->
            channel.setMethodCallHandler { call, reply ->
                if (call.method != "databaseDirectory") {
                    reply.notImplemented()
                } else {
                    try {
                        val directory = File(applicationContext.noBackupFilesDir, "scanner")
                        if (!directory.isDirectory && !directory.mkdirs() && !directory.isDirectory) {
                            throw IOException("Private storage unavailable.")
                        }
                        reply.success(directory.canonicalPath)
                    } catch (_: Exception) {
                        reply.error("privateStorageUnavailable", null, null)
                    }
                }
            }
        }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val leaseStore = AndroidLeaseStore(applicationContext)
        leaseChannel = MethodChannel(
            messenger,
            "dev.scanner.qrscanner/lease",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also { it.setMethodCallHandler(leaseStore::handle) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        shareChannel?.let(androidShareInbox::detach)
        shareChannel = null
        actionsChannel?.setMethodCallHandler(null)
        actionsChannel = null
        pendingWifiReply?.respond("failed")
        pendingWifiReply = null
        storageChannel?.setMethodCallHandler(null)
        storageChannel = null
        leaseChannel?.setMethodCallHandler(null)
        leaseChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val launchedFromHistory = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !launchedFromHistory) {
            androidShareInbox.receive(applicationContext, intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        shareChannel?.let(androidShareInbox::activate)
        androidShareInbox.receive(applicationContext, intent)
    }

    override fun onResume() {
        super.onResume()
        shareChannel?.let(androidShareInbox::activate)
    }

    private fun performAction(call: io.flutter.plugin.common.MethodCall, reply: MethodChannel.Result) {
        if (call.method != "performAction") {
            reply.notImplemented()
            return
        }
        val request = call.arguments as? Map<*, *>
        val kind = request?.get("kind") as? String
        val fields = request?.get("args") as? Map<*, *>
        if (kind == null || fields == null) {
            reply.respond("failed")
            return
        }
        val args = ActionFields(fields)
        try {
            if (kind == "wifi") {
                addWifiNetwork(args, reply)
                return
            }
            if (kind == "copyWifiName") {
                val ssid = args.required("ssid", 4096)
                val clipboard = getSystemService(ClipboardManager::class.java)
                if (clipboard == null) {
                    reply.respond("unsupported")
                    return
                }
                clipboard.setPrimaryClip(wifiNameClip(ssid))
                reply.respond("completed")
                return
            }
            val intent = when (kind) {
                "browser" -> {
                    val url = args.required("url", 16384)
                    val parsed = URI(url)
                    require(parsed.scheme in setOf("http", "https") && !parsed.host.isNullOrEmpty())
                    Intent(Intent.ACTION_VIEW, Uri.parse(url))
                }
                "maps" -> {
                    val latitude = args.coordinate("latitude", 90.0)
                    val longitude = args.coordinate("longitude", 180.0)
                    Intent(Intent.ACTION_VIEW, Uri.parse("geo:$latitude,$longitude?q=$latitude,$longitude"))
                }
                "dial" -> Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", args.phone("number"), null))
                "sms" -> Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", args.phone("number"), null))
                    .apply { args.text("body", multiline = true)?.let { putExtra("sms_body", it) } }
                "email" -> Intent(Intent.ACTION_SENDTO, Uri.fromParts("mailto", args.mailbox("recipient"), null))
                    .apply {
                        args.text("subject")?.let { putExtra(Intent.EXTRA_SUBJECT, it) }
                        args.text("body", multiline = true)?.let { putExtra(Intent.EXTRA_TEXT, it) }
                    }
                "contact" -> Intent(Intent.ACTION_INSERT, ContactsContract.Contacts.CONTENT_URI)
                    .apply {
                        putExtra(ContactsContract.Intents.Insert.NAME, args.required("name", 512))
                        args.text("number")?.let {
                            putExtra(ContactsContract.Intents.Insert.PHONE, args.phone("number"))
                        }
                        args.text("email")?.let {
                            putExtra(ContactsContract.Intents.Insert.EMAIL, args.mailbox("email"))
                        }
                    }
                "calendar" -> calendarIntent(args)
                "wifiSettings" -> Intent(Settings.ACTION_WIFI_SETTINGS)
                else -> {
                    reply.respond("unsupported")
                    return
                }
            }
            startActivity(intent)
            reply.respond("completed")
        } catch (_: ActivityNotFoundException) {
            reply.respond("unsupported")
        } catch (_: SecurityException) {
            reply.respond("denied")
        } catch (_: IllegalArgumentException) {
            reply.respond("failed")
        } catch (_: URISyntaxException) {
            reply.respond("failed")
        }
    }

    private fun calendarIntent(args: ActionFields): Intent {
        val start = args.timestamp("startMillis")
        val end = args.timestamp("endMillis")
        require(end > start)
        return Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI).apply {
            putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
            putExtra(CalendarContract.EXTRA_EVENT_END_TIME, end)
            putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, args.boolean("allDay"))
            args.text("title")?.let { putExtra(CalendarContract.Events.TITLE, it) }
            args.text("location")?.let { putExtra(CalendarContract.Events.EVENT_LOCATION, it) }
            args.text("description", multiline = true)?.let {
                putExtra(CalendarContract.Events.DESCRIPTION, it)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun addWifiNetwork(args: ActionFields, reply: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            reply.respond("unsupported")
            return
        }
        if (pendingWifiReply != null) {
            reply.respond("failed")
            return
        }
        val ssid = args.required("ssid", 32)
        val security = args.required("security", 8)
        val password = args.text("password", 64)
        val builder = WifiNetworkSuggestion.Builder()
            .setSsid(ssid)
            .setIsHiddenSsid(args.boolean("hidden"))
        when (security) {
            "NOPASS" -> require(password == null)
            "WPA", "WPA2" -> {
                require(password != null && password.length in 8..63 && password.all { it in ' '..'~' })
                builder.setWpa2Passphrase(password)
            }
            "WPA3", "SAE" -> {
                require(password != null && password.length in 1..63 && password.all { it in ' '..'~' })
                builder.setWpa3Passphrase(password)
            }
            else -> {
                reply.respond("unsupported")
                return
            }
        }
        val intent = Intent(Settings.ACTION_WIFI_ADD_NETWORKS)
            .putParcelableArrayListExtra(Settings.EXTRA_WIFI_NETWORK_LIST, arrayListOf(builder.build()))
        pendingWifiReply = reply
        try {
            startActivityForResult(intent, wifiRequestCode)
        } catch (error: RuntimeException) {
            pendingWifiReply = null
            throw error
        }
    }

    @Deprecated("The system Wi-Fi Settings intent returns an Activity result.")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != wifiRequestCode) return
        val reply = pendingWifiReply ?: return
        pendingWifiReply = null
        val status = when (resultCode) {
            Activity.RESULT_CANCELED -> "denied"
            Activity.RESULT_OK -> when (
                data?.getIntegerArrayListExtra(Settings.EXTRA_WIFI_NETWORK_RESULT_LIST)?.singleOrNull()
            ) {
                Settings.ADD_WIFI_RESULT_SUCCESS, Settings.ADD_WIFI_RESULT_ALREADY_EXISTS -> "completed"
                else -> "failed"
            }
            else -> "failed"
        }
        reply.respond(status)
    }

    private companion object {
        const val wifiRequestCode = 0x5152
    }
}

// Android 13+ hides sensitive clipboard previews; pasting remains explicit.
internal fun wifiNameClip(ssid: String): ClipData =
    ClipData.newPlainText("Network name", ssid).apply {
        description.extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
    }

private fun MethodChannel.Result.respond(status: String) = success(mapOf("status" to status))

private class ActionFields(private val values: Map<*, *>) {
    fun text(key: String, limit: Int = 4096, multiline: Boolean = false): String? {
        if (!values.containsKey(key)) return null
        val value = values[key] as? String ?: throw IllegalArgumentException()
        require(value.toByteArray(Charsets.UTF_8).size <= limit)
        require(value.none { it.isISOControl() && !(multiline && it in "\r\n\t") })
        return value
    }

    fun required(key: String, limit: Int): String =
        text(key, limit)?.takeIf { it.isNotEmpty() } ?: throw IllegalArgumentException()

    fun phone(key: String): String = required(key, 64).also {
        require(Regex("""\+?[0-9().-]+""").matches(it) && it.count { c -> c in '0'..'9' } in 3..15)
    }

    fun mailbox(key: String): String = required(key, 254).also {
        require(Regex("""[A-Za-z0-9.!#$&'*+/_=?^|{}~\-]+@[A-Za-z0-9.-]+""").matches(it))
    }

    fun coordinate(key: String, max: Double): Double =
        required(key, 32).toDouble().also { require(it.isFinite() && it in -max..max) }

    fun boolean(key: String): Boolean = values[key] as? Boolean ?: throw IllegalArgumentException()

    fun timestamp(key: String): Long {
        val value = when (val raw = values[key]) {
            is Int -> raw.toLong()
            is Long -> raw
            else -> throw IllegalArgumentException()
        }
        require(value in -62135596800000L..253402300799999L)
        return value
    }
}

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
