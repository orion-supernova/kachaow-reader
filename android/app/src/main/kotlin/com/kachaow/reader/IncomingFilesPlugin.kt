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
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Hands Dart the books other apps sent to Ka-Chaow.
 *
 * [ImportActivity] copies them into the incoming queue on disk
 * ([IncomingFiles]); this plugin reads that queue. Dart
 * (`lib/features/library/incoming_files.dart`) drains it with `takePending`
 * once the app is ready and is nudged with `filesAvailable` whenever more
 * arrive, so a cold start and a share while running take the same path.
 *
 * The queue lives on disk, not in memory, so nothing is lost to an activity
 * recreation or process death: a new plugin instance offers every entry
 * still there. Dart deletes an entry's folder once it has imported it;
 * that is the acknowledgement. Within one instance an entry is offered
 * only once. The iOS twin is ios/Runner/IncomingFilesPlugin.swift.
 */
class IncomingFilesPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var io: ExecutorService? = null

    /** Entry folders already handed to this engine's Dart (io thread only). */
    private val handedOut = mutableSetOf<String>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        io = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        live.add(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        live.remove(this)
        channel?.setMethodCallHandler(null)
        channel = null
        io?.shutdown()
        io = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takePending" -> {
                val ctx = context
                val executor = io
                if (ctx == null || executor == null) {
                    result.success(ArrayList<Map<String, Any?>>())
                    return
                }
                try {
                    executor.execute {
                        val entries = IncomingFiles.takeNew(ctx, handedOut)
                        main.post { result.success(ArrayList(entries)) }
                    }
                } catch (_: RejectedExecutionException) {
                    result.success(ArrayList<Map<String, Any?>>())
                }
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        const val CHANNEL = "kachaow/incoming_files"

        private val main = Handler(Looper.getMainLooper())

        /** Attached instances (main thread only). */
        private val live = mutableSetOf<IncomingFilesPlugin>()

        /** Tells a running app's Dart that the queue has new files. */
        fun notifyArrived() {
            main.post {
                for (plugin in live) plugin.channel?.invokeMethod("filesAvailable", null)
            }
        }
    }
}

/**
 * The incoming queue on disk:
 *
 *     cache/incoming/<batch>/<n>/<file name>   a copied file
 *     cache/incoming/<batch>/<n>/.unreadable   couldn't be read; holds the name
 *
 * One batch per share, so files sent together reach Dart together. A batch
 * is copied under `.staging-<batch>` and renamed into place when complete,
 * so a half-copied file is never offered.
 */
object IncomingFiles {
    private const val DIR = "incoming"
    private const val STAGING = ".staging-"
    private const val UNREADABLE = ".unreadable"

    /** A staging folder this old was left by a copy that died. */
    private const val STALE_STAGING_MS = 60L * 60 * 1000

    private fun root(context: Context) = File(context.cacheDir, DIR)

    /** The content:// or file:// URIs [intent] carries, if any. */
    fun urisOf(intent: Intent): List<Uri> {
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

    /**
     * Shared text ([Intent.EXTRA_TEXT], e.g. a page's link from a browser's
     * share sheet), or null. Capped: a link never needs more.
     */
    fun sharedTextOf(intent: Intent): String? {
        if (intent.action != Intent.ACTION_SEND) return null
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        val combined = listOfNotNull(subject, text).joinToString("\n").trim()
        return combined.take(8192).ifBlank { null }
    }

    /**
     * Queues shared [text] as a `.weblink` file (see
     * `kSharedLinkExtension` in incoming_files.dart), which Dart imports
     * as a web article. Blocking; call it off the main thread.
     */
    fun stageText(context: Context, text: String) {
        val root = root(context)
        val batch = "${System.currentTimeMillis()}-${UUID.randomUUID().toString().take(8)}"
        val staging = File(root, "$STAGING$batch")
        val entry = File(staging, "0").apply { mkdirs() }
        try {
            File(entry, "shared.weblink").writeText(text)
        } catch (_: Exception) {
            staging.deleteRecursively()
            return
        }
        if (!staging.renameTo(File(root, batch))) staging.deleteRecursively()
    }

    /**
     * Copies [uris] into a new batch of the queue. Blocking: call it off the
     * main thread, while the caller still holds the read grant.
     */
    fun stage(context: Context, uris: List<Uri>) {
        val root = root(context)
        val batch = "${System.currentTimeMillis()}-${UUID.randomUUID().toString().take(8)}"
        val staging = File(root, "$STAGING$batch")
        staging.mkdirs()
        uris.forEachIndexed { i, uri ->
            val entry = File(staging, i.toString()).apply { mkdirs() }
            val name = displayName(context, uri)
            if (!copyIn(context, uri, File(entry, name))) {
                entry.listFiles()?.forEach { it.delete() }
                try {
                    File(entry, UNREADABLE).writeText(name)
                } catch (_: Exception) {
                }
            }
        }
        if (!staging.renameTo(File(root, batch))) staging.deleteRecursively()
    }

    /**
     * Every queued entry not in [handedOut], oldest first, as `{name, path}`
     * (path null when the file couldn't be read). Copied files stay until
     * Dart deletes their folder; unreadable ones are dropped once reported.
     * Also clears out empty batches and dead staging folders.
     */
    fun takeNew(context: Context, handedOut: MutableSet<String>): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val present = mutableSetOf<String>()
        val batches = root(context).listFiles()?.filter { it.isDirectory }?.sortedBy { it.name }
            ?: emptyList()
        for (batch in batches) {
            if (batch.name.startsWith(STAGING)) {
                val age = System.currentTimeMillis() - batch.lastModified()
                if (age > STALE_STAGING_MS) batch.deleteRecursively()
                continue
            }
            val entries = batch.listFiles()?.filter { it.isDirectory }
                ?.sortedBy { it.name.toIntOrNull() ?: Int.MAX_VALUE } ?: emptyList()
            for (entry in entries) {
                val key = entry.absolutePath
                val marker = File(entry, UNREADABLE)
                val file = entry.listFiles()?.firstOrNull { it.isFile && !it.name.startsWith(".") }
                when {
                    file != null -> {
                        present.add(key)
                        if (handedOut.add(key)) {
                            out.add(mapOf("name" to file.name, "path" to file.absolutePath))
                        }
                    }
                    marker.exists() -> {
                        val name = try { marker.readText() } catch (_: Exception) { "" }
                        out.add(mapOf("name" to name.ifBlank { "book" }, "path" to null))
                        entry.deleteRecursively()
                    }
                    else -> entry.deleteRecursively()
                }
            }
            if (batch.list()?.isEmpty() == true) batch.delete()
        }
        // Forget what Dart has finished with.
        handedOut.retainAll(present)
        return out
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

    /** Copies [uri] to [dest]; false if it couldn't be read. */
    private fun copyIn(context: Context, uri: Uri, dest: File): Boolean =
        try {
            val input = context.contentResolver.openInputStream(uri)
            input?.use { src -> dest.outputStream().use { src.copyTo(it) } }
            input != null
        } catch (_: Exception) {
            false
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
            .trimStart('.')
            .ifBlank { "book" }
        if (!base.contains('.')) {
            val mime = try { context.contentResolver.getType(uri) } catch (_: Exception) { null }
            val ext = mime?.let { EXTRA_MIME_EXTENSIONS[it] }
                ?: mime?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
            if (ext != null) base = "$base.$ext"
        }
        return base
    }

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
