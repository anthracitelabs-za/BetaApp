package dev.scanner.qrscanner

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException

private val androidShareInbox by lazy { AndroidShareInbox() }

class MainActivity : FlutterActivity() {
    private var shareChannel: MethodChannel? = null
    private var actionsChannel: MethodChannel? = null
    private var storageChannel: MethodChannel? = null
    private var leaseChannel: MethodChannel? = null
    private val codeActions = CodeActions(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = androidShareInbox.attach(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        actionsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.scanner.qrscanner/actions",
        ).also { it.setMethodCallHandler(codeActions::handle) }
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
        codeActions.detach()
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

    @Deprecated("The system Wi-Fi Settings intent returns an Activity result.")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        codeActions.onActivityResult(requestCode, resultCode, data)
    }
}
