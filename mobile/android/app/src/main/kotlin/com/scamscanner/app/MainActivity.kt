package com.scamscanner.app

import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.upishield.upi_shield_app/share_intent"
        private const val SHARE_INTAKE_DIR = "shared_intake"
        private const val STALE_FILE_MAX_AGE_MS = 24L * 60L * 60L * 1000L
        private const val MAX_SHARED_IMAGE_BYTES = 15L * 1024L * 1024L
        private const val DEDUP_WINDOW_MS = 3000L
        private const val MAX_TEXT_CHARS = 8192
        private val ALLOWED_UPI_HOSTS = setOf("pay", "mandate", "collect")
    }

    private var methodChannel: MethodChannel? = null
    private var pendingInitialPayload: Map<String, Any?>? = null
    private var lastHandledDigest: String? = null
    private var lastHandledTimestampMs: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        cleanupStaleSharedFiles()
        // Ignore config-change/rotation replays (savedInstanceState != null) and launcher history.
        if (savedInstanceState == null && !isLaunchedFromHistory(intent)) {
            val candidate = extractIntentPayload(intent)
            if (candidate != null && !isDuplicateShare(intent)) {
                pendingInitialPayload = candidate
            }
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Update Activity intent immediately so getReferrer() reflects the new caller.
        setIntent(intent)
        cleanupStaleSharedFiles()

        if (isLaunchedFromHistory(intent)) return
        if (isDuplicateShare(intent)) return

        val payload = extractIntentPayload(intent) ?: return
        val channel = methodChannel
        if (channel != null) {
            runOnUiThread {
                channel.invokeMethod("onNewIntent", payload)
            }
        } else {
            pendingInitialPayload = payload
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialShare", "getInitialIntent" -> {
                    val payload = pendingInitialPayload
                    pendingInitialPayload = null
                    result.success(payload)
                }
                "clearSharedFile" -> {
                    val path = call.argument<String>("path")
                    result.success(deleteSafeCacheFile(path))
                }
                else -> result.notImplemented()
            }
        }
        methodChannel = channel
    }

    private fun isLaunchedFromHistory(intent: Intent?): Boolean {
        if (intent == null) return false
        return (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
    }

    private fun isDuplicateShare(intent: Intent?): Boolean {
        val safeIntent = intent ?: return false
        val action = safeIntent.action ?: return false
        if (action == Intent.ACTION_MAIN) return false

        val firstStream = extractStreamUris(safeIntent).firstOrNull()?.toString().orEmpty()
        val rawFingerprint = buildString {
            append(action).append('|')
            append(safeIntent.type.orEmpty()).append('|')
            append(safeIntent.dataString.orEmpty()).append('|')
            append(firstStream).append('|')
            append(safeIntent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString().orEmpty()).append('|')
            append(safeIntent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty())
        }
        val digest = sha256Short(rawFingerprint)
        val now = System.currentTimeMillis()
        if (digest == lastHandledDigest && (now - lastHandledTimestampMs) < DEDUP_WINDOW_MS) {
            return true
        }
        lastHandledDigest = digest
        lastHandledTimestampMs = now
        return false
    }

    private fun sha256Short(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return bytes.take(12).joinToString("") { "%02x".format(it) }
    }

    private fun extractIntentPayload(intent: Intent?): Map<String, Any?>? {
        val safeIntent = intent ?: return null
        val action = safeIntent.action ?: return null
        val softReferrer = extractSoftReferrer()

        return when (action) {
            Intent.ACTION_VIEW -> {
                val uri = safeIntent.data ?: return null
                val scheme = uri.scheme?.lowercase(Locale.US)
                val host = uri.host?.lowercase(Locale.US)
                if (scheme != "upi" || host !in ALLOWED_UPI_HOSTS) {
                    return null
                }
                mapOf(
                    "action" to "VIEW_URI",
                    "rawText" to uri.toString(),
                    "imagePath" to null,
                    "referrer" to softReferrer,
                    "callerSource" to deriveCallerSource(softReferrer, isView = true),
                    "extraImagesSkipped" to 0,
                )
            }
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE ->
                extractSendPayload(safeIntent, softReferrer, isMultiple = action == Intent.ACTION_SEND_MULTIPLE)
            else -> null
        }
    }

    private fun extractSendPayload(
        intent: Intent,
        softReferrer: String?,
        isMultiple: Boolean,
    ): Map<String, Any?>? {
        val streamUris = extractStreamUris(intent)
        val firstUri = streamUris.firstOrNull()
        val extraImagesSkipped = if (streamUris.size > 1) streamUris.size - 1 else 0
        val captionOrText = extractCombinedText(intent)

        val declaredMime = intent.type?.lowercase(Locale.US)
            ?: firstUri?.let {
                runCatching { contentResolver.getType(it)?.lowercase(Locale.US) }.getOrNull()
            }

        val isImageIntent = firstUri != null && (
            declaredMime == null ||
                declaredMime.startsWith("image/") ||
                declaredMime == "*/*"
            )

        if (isImageIntent && firstUri != null) {
            val resolvedMime = runCatching {
                contentResolver.getType(firstUri)?.lowercase(Locale.US)
            }.getOrNull() ?: declaredMime ?: "image/jpeg"

            if (resolvedMime.startsWith("image/")) {
                val cachedFile = copyContentUriToRandomCacheFile(firstUri, resolvedMime)
                if (cachedFile != null) {
                    return mapOf(
                        "action" to "SEND_IMAGE",
                        // Preserve caption/subject alongside image for combo screenshot+caption analysis.
                        "rawText" to captionOrText.ifEmpty { null },
                        "imagePath" to cachedFile.absolutePath,
                        "referrer" to softReferrer,
                        "callerSource" to deriveCallerSource(softReferrer ?: "UNKNOWN", isView = false),
                        "extraImagesSkipped" to extraImagesSkipped,
                        "isMultipleSend" to isMultiple,
                    )
                }
            }
        }

        if (captionOrText.isNotEmpty() &&
            (declaredMime == null || declaredMime.startsWith("text/") || declaredMime == "*/*")
        ) {
            return mapOf(
                "action" to "SEND_TEXT",
                "rawText" to captionOrText,
                "imagePath" to null,
                "referrer" to softReferrer,
                "callerSource" to deriveCallerSource(softReferrer ?: "UNKNOWN", isView = false),
                "extraImagesSkipped" to 0,
            )
        }

        return null
    }

    private fun extractCombinedText(intent: Intent): String {
        val textExtra = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val subjectExtra = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()?.trim().orEmpty()
        val clipText = if (textExtra.isEmpty()) extractClipDataText(intent.clipData) else ""

        val primaryText = textExtra.ifEmpty { clipText }
        return buildString {
            if (subjectExtra.isNotEmpty() && !primaryText.contains(subjectExtra)) {
                append(subjectExtra)
                if (primaryText.isNotEmpty()) append('\n')
            }
            append(primaryText)
        }.trim().take(MAX_TEXT_CHARS)
    }

    private fun extractClipDataText(clipData: ClipData?): String {
        if (clipData == null || clipData.itemCount <= 0) return ""
        val buffer = StringBuilder()
        for (i in 0 until clipData.itemCount) {
            val itemText = clipData.getItemAt(i)?.text?.toString()?.trim().orEmpty()
            if (itemText.isNotEmpty()) {
                if (buffer.isNotEmpty()) buffer.append('\n')
                buffer.append(itemText)
            }
        }
        return buffer.toString().trim()
    }

    private fun extractStreamUris(intent: Intent): List<Uri> {
        val collected = LinkedHashSet<Uri>()

        if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            val multiList = IntentCompat.getParcelableArrayListExtra(
                intent,
                Intent.EXTRA_STREAM,
                Uri::class.java,
            )
            if (multiList != null) {
                collected.addAll(multiList.filterNotNull())
            }
        } else {
            val single = IntentCompat.getParcelableExtra(
                intent,
                Intent.EXTRA_STREAM,
                Uri::class.java,
            )
            if (single != null) {
                collected.add(single)
            }
        }

        // Fallback to ClipData when EXTRA_STREAM is absent or partial.
        if (collected.isEmpty()) {
            val clip = intent.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { collected.add(it) }
                }
            }
        }

        return collected.toList()
    }

    private fun copyContentUriToRandomCacheFile(uri: Uri, declaredMime: String): File? {
        // Strictly allow content:// streams; block file:// paths and never trust _display_name.
        if (!"content".equals(uri.scheme, ignoreCase = true)) {
            return null
        }

        val resolvedMime = runCatching { contentResolver.getType(uri)?.lowercase(Locale.US) }
            .getOrNull()
            ?: declaredMime
        if (!resolvedMime.startsWith("image/")) {
            return null
        }

        val ext = when {
            resolvedMime.contains("png") -> ".png"
            resolvedMime.contains("webp") -> ".webp"
            else -> ".jpg"
        }

        val intakeDir = sharedIntakeDir()
        if (!intakeDir.exists() && !intakeDir.mkdirs()) {
            return null
        }

        val destFile = File(intakeDir, "${UUID.randomUUID()}$ext")
        val canonicalIntake = intakeDir.canonicalPath
        if (!destFile.canonicalPath.startsWith(canonicalIntake + File.separator)) {
            return null
        }

        return try {
            var copiedBytes = 0L
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val read = input.read(buffer)
                        if (read == -1) break
                        copiedBytes += read
                        if (copiedBytes > MAX_SHARED_IMAGE_BYTES) {
                            destFile.delete()
                            return null
                        }
                        output.write(buffer, 0, read)
                    }
                    output.flush()
                }
            } ?: return null

            if (copiedBytes <= 0L) {
                destFile.delete()
                null
            } else {
                destFile
            }
        } catch (_: SecurityException) {
            destFile.delete()
            null
        } catch (_: Exception) {
            destFile.delete()
            null
        }
    }

    private fun sharedIntakeDir(): File = File(cacheDir, SHARE_INTAKE_DIR)

    private fun deleteSafeCacheFile(rawPath: String?): Boolean {
        if (rawPath.isNullOrBlank()) return false
        return try {
            val intakeCanonical = sharedIntakeDir().canonicalPath
            val target = File(rawPath)
            if (target.canonicalPath.startsWith(intakeCanonical + File.separator) && target.isFile) {
                target.delete()
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun cleanupStaleSharedFiles() {
        val dir = sharedIntakeDir()
        val files = dir.listFiles() ?: return
        val cutoffMs = System.currentTimeMillis() - STALE_FILE_MAX_AGE_MS
        for (file in files) {
            if (file.isFile && file.lastModified() < cutoffMs) {
                file.delete()
            }
        }
    }

    private fun extractSoftReferrer(): String {
        return try {
            val host = referrer?.host?.trim()
            if (host.isNullOrEmpty()) "UNKNOWN" else host
        } catch (_: SecurityException) {
            "UNKNOWN"
        } catch (_: Exception) {
            "UNKNOWN"
        }
    }

    private fun deriveCallerSource(referrerHost: String, isView: Boolean): String {
        val normalized = referrerHost.lowercase(Locale.US)
        return when {
            normalized.contains("whatsapp") -> "WHATSAPP_SHARE"
            normalized.contains("telegram") -> "TELEGRAM_SHARE"
            normalized.contains("messaging") || normalized.contains("mms") -> "SMS_SHARE"
            normalized.contains("chrome") || normalized.contains("browser") -> "BROWSER_LINK"
            normalized.contains("photos") || normalized.contains("gallery") -> "GALLERY_SHARE"
            isView -> "EXTERNAL_VIEW"
            else -> "EXTERNAL_SHARE"
        }
    }
}
