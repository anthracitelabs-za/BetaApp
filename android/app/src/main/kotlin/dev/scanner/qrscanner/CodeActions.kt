package dev.scanner.qrscanner

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.PersistableBundle
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.net.URI
import java.net.URISyntaxException

internal class CodeActions(private val activity: Activity) {
    private var pendingWifiReply: MethodChannel.Result? = null

    fun detach() {
        pendingWifiReply?.respond("failed")
        pendingWifiReply = null
    }

    fun handle(call: io.flutter.plugin.common.MethodCall, reply: MethodChannel.Result) {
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
                val clipboard = activity.getSystemService(ClipboardManager::class.java)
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
            activity.startActivity(intent)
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
            activity.startActivityForResult(intent, wifiRequestCode)
        } catch (error: RuntimeException) {
            pendingWifiReply = null
            throw error
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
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
