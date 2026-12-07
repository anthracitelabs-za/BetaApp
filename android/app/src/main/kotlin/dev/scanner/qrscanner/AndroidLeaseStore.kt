package dev.scanner.qrscanner

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

internal class AndroidLeaseStore(context: Context) {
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
