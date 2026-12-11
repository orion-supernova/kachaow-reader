package com.kachaow.reader

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.util.concurrent.Executors

/**
 * The folder highlights are exported into for Obsidian (the vault, or a
 * folder in it): a Storage Access Framework tree picked once with
 * ACTION_OPEN_DOCUMENT_TREE, its read/write grant persisted, its URI kept
 * in preferences.
 *
 * Dart side: lib/features/highlights_export/export_folder.dart. Methods:
 * `pickFolder` → name or null, `folderName` → name or null,
 * `writeFile {name, content}` → "ok" | "noFolder" | "lost" | "failed",
 * `clear`. The iOS twin is ios/Runner/ExportFolderPlugin.swift.
 */
class ExportFolderPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var pendingPick: MethodChannel.Result? = null
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        context = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        activity = b.activity
        binding = b
        b.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) =
        onAttachedToActivity(b)

    override fun onDetachedFromActivity() {
        binding?.removeActivityResultListener(this)
        binding = null
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.success(null)
            return
        }
        when (call.method) {
            "pickFolder" -> pick(result)
            "folderName" -> io.execute {
                val name = savedTree(ctx)?.let { tree ->
                    if (hasGrant(ctx, tree)) displayName(ctx, tree) else null
                }
                main.post { result.success(name) }
            }
            "clear" -> {
                savedTree(ctx)?.let { tree ->
                    try {
                        ctx.contentResolver.releasePersistableUriPermission(tree, FLAGS)
                    } catch (_: Exception) {
                    }
                }
                prefs(ctx).edit().remove(KEY).apply()
                result.success(null)
            }
            "writeFile" -> {
                val name = call.argument<String>("name")
                val content = call.argument<String>("content")
                if (name == null || content == null) {
                    result.success("failed")
                    return
                }
                io.execute {
                    val r = write(ctx, name, content)
                    main.post { result.success(r) }
                }
            }
            else -> result.notImplemented()
        }
    }

    // ---- Picking ----------------------------------------------------------

    private fun pick(result: MethodChannel.Result) {
        val act = activity
        if (act == null) {
            result.success(null)
            return
        }
        pendingPick?.success(null)
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            FLAGS or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
        )
        try {
            act.startActivityForResult(intent, REQUEST)
        } catch (_: Exception) {
            pendingPick = null
            result.success(null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pendingPick ?: return true
        pendingPick = null
        val ctx = context
        val tree = data?.data
        if (resultCode != Activity.RESULT_OK || tree == null || ctx == null) {
            result.success(null)
            return true
        }
        try {
            ctx.contentResolver.takePersistableUriPermission(tree, FLAGS)
        } catch (_: Exception) {
            result.success(null)
            return true
        }
        // Release the previous folder's grant: apps may hold only so many.
        savedTree(ctx)?.let { old ->
            if (old != tree) {
                try {
                    ctx.contentResolver.releasePersistableUriPermission(old, FLAGS)
                } catch (_: Exception) {
                }
            }
        }
        prefs(ctx).edit().putString(KEY, tree.toString()).apply()
        io.execute {
            val name = displayName(ctx, tree)
            main.post { result.success(name) }
        }
        return true
    }

    // ---- Writing ----------------------------------------------------------

    private fun write(ctx: Context, name: String, content: String): String {
        val tree = savedTree(ctx) ?: return "noFolder"
        if (!hasGrant(ctx, tree)) return "lost"
        val resolver = ctx.contentResolver
        return try {
            val parent = DocumentsContract.buildDocumentUriUsingTree(
                tree, DocumentsContract.getTreeDocumentId(tree),
            )
            val existing = findChild(ctx, tree, name)
            val target = existing ?: DocumentsContract.createDocument(
                resolver, parent, "text/markdown", name,
            ) ?: return "failed"
            // "wt": write and truncate, so a shorter re-export leaves no tail.
            val out = resolver.openOutputStream(target, "wt") ?: return "failed"
            out.use { it.write(content.toByteArray(Charsets.UTF_8)) }
            "ok"
        } catch (_: java.io.FileNotFoundException) {
            "lost"
        } catch (_: SecurityException) {
            "lost"
        } catch (_: Exception) {
            "failed"
        }
    }

    private fun findChild(ctx: Context, tree: Uri, name: String): Uri? {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(
            tree, DocumentsContract.getTreeDocumentId(tree),
        )
        ctx.contentResolver.query(
            children,
            arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            ),
            null, null, null,
        )?.use { c ->
            while (c.moveToNext()) {
                if (c.getString(1) == name) {
                    return DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0))
                }
            }
        }
        return null
    }

    private fun displayName(ctx: Context, tree: Uri): String? = try {
        val doc = DocumentsContract.buildDocumentUriUsingTree(
            tree, DocumentsContract.getTreeDocumentId(tree),
        )
        ctx.contentResolver.query(
            doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null,
        )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    } catch (_: Exception) {
        null
    }

    private fun hasGrant(ctx: Context, tree: Uri): Boolean =
        ctx.contentResolver.persistedUriPermissions.any {
            it.uri == tree && it.isWritePermission
        }

    private fun savedTree(ctx: Context): Uri? =
        prefs(ctx).getString(KEY, null)?.let { Uri.parse(it) }

    private fun prefs(ctx: Context) =
        ctx.getSharedPreferences("kachaow_export_folder", Context.MODE_PRIVATE)

    companion object {
        const val CHANNEL = "kachaow/export_folder"
        private const val KEY = "tree"
        private const val REQUEST = 0x4B45 // "KE"
        private const val FLAGS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
