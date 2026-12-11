package com.kachaow.reader

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Files other apps hand to Ka-Chaow: "Open with" (ACTION_VIEW) and the
 * share sheet (ACTION_SEND / ACTION_SEND_MULTIPLE), per the intent filters
 * on MainActivity.
 *
 * Each content:// (or file://) URI is copied through the ContentResolver
 * into cache/incoming/<uuid>/ while the grant is still valid, then queued.
 * Dart (`lib/features/library/incoming_files.dart`) drains the queue with
 * `takePending` once the app is ready and is nudged with `filesAvailable`
 * whenever more arrive, so a cold start and a share while running take the
 * same path. The iOS twin is ios/Runner/IncomingFilesPlugin.swift.
 */
class IncomingFilesPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private val pending = mutableListOf<Map<String, Any?>>()
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takePending" -> {
                result.success(ArrayList(pending))
                pending.clear()
            }
            else -> result.notImplemented()
        }
    }

    /** Queues the files [intent] carries, if any. Returns whether it had any. */
    fun handleIntent(context: Context, intent: Intent?): Boolean {
        val uris = urisOf(intent ?: return false)
        if (uris.isEmpty()) return false
        val resolverContext = context.applicationContext
        io.execute {
            val entries = uris.map { copyIn(resolverContext, it) }
            main.post {
                pending.addAll(entries)
                channel?.invokeMethod("filesAvailable", null)
            }
        }
        return true
    }

    private fun urisOf(intent: Intent): List<Uri> {
        val out = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { out.add(it) }
            Intent.ACTION_SEND -> streamExtra(intent)?.let { out.add(it) }
            Intent.ACTION_SEND_MULTIPLE -> out.addAll(streamListExtra(intent))
            else -> return out
        }
        // Some senders put the files only in the ClipData.
        if (out.isEmpty()) {
            intent.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { out.add(it) }
            }
        }
        return out.filter { it.scheme == "content" || it.scheme == "file" }.distinct()
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri> =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
        }?.filterNotNull() ?: emptyList()

    /** Copies [uri] into a fresh cache folder: `{name, path}`, path null on failure. */
    private fun copyIn(context: Context, uri: Uri): Map<String, Any?> {
        val name = displayName(context, uri)
        return try {
            val dir = File(context.cacheDir, "incoming/${UUID.randomUUID()}")
            dir.mkdirs()
            val dest = File(dir, name)
            val input = context.contentResolver.openInputStream(uri)
                ?: return mapOf("name" to name, "path" to null)
            input.use { src -> dest.outputStream().use { src.copyTo(it) } }
            mapOf("name" to name, "path" to dest.absolutePath)
        } catch (_: Exception) {
            mapOf("name" to name, "path" to null)
        }
    }

    /**
     * The file's name, as the provider reports it. When that has no
     * extension (some senders), one is derived from the MIME type so the
     * importer can tell the format.
     */
    private fun displayName(context: Context, uri: Uri): String {
        var name: String? = null
        if (uri.scheme == "content") {
            try {
                context.contentResolver.query(
                    uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
                )?.use { c ->
                    if (c.moveToFirst()) {
                        val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (i >= 0) name = c.getString(i)
                    }
                }
            } catch (_: Exception) {
            }
        }
        var base = (name ?: uri.lastPathSegment ?: "book")
            .substringAfterLast('/')
            .replace(Regex("[\\\\:*?\"<>|]"), "_")
            .ifBlank { "book" }
        if (!base.contains('.')) {
            val mime = try { context.contentResolver.getType(uri) } catch (_: Exception) { null }
            val ext = mime?.let { EXTRA_MIME_EXTENSIONS[it] }
                ?: mime?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
            if (ext != null) base = "$base.$ext"
        }
        return base
    }

    companion object {
        const val CHANNEL = "kachaow/incoming_files"

        /** MIME types Android's MimeTypeMap may not know. */
        private val EXTRA_MIME_EXTENSIONS = mapOf(
            "application/epub+zip" to "epub",
            "application/x-mobipocket-ebook" to "mobi",
            "application/vnd.amazon.ebook" to "azw",
            "application/vnd.amazon.mobi8-ebook" to "azw3",
            "application/x-mobi8-ebook" to "azw3",
            "application/x-fictionbook+xml" to "fb2",
            "application/x-fictionbook" to "fb2",
            "text/markdown" to "md",
            "text/x-markdown" to "md",
            "application/rtf" to "rtf",
            "text/rtf" to "rtf",
        )
    }
}
