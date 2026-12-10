package com.kachaow.reader

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.Locale

/**
 * Look Up and Translate for the reader's selection menu
 * (`ka_chow_reader/lookup`), Android side. Offline-first:
 *
 *  - `lookUp` — `ACTION_PROCESS_TEXT` (the same "Define" / dictionary entries
 *    the system text toolbar offers), then a dictionary app answering
 *    `ACTION_DEFINE`, then — ONLINE — a web search for the definition.
 *  - `translate` — Google Translate's own `PROCESS_TEXT` handler when it is
 *    installed (offline once its language packs are downloaded), else —
 *    ONLINE — the Google Translate website.
 *
 * Resolves to whether something was shown.
 */
class LookupPlugin : FlutterPlugin, MethodCallHandler, ActivityAware {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/lookup")
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        val text = call.argument<String>("text")?.trim()
        if (text.isNullOrEmpty()) {
            result.success(false)
            return
        }
        when (call.method) {
            "lookUp" -> result.success(lookUp(text))
            "translate" -> result.success(
                translate(text, call.argument<String>("targetLanguage"))
            )
            else -> result.notImplemented()
        }
    }

    private fun lookUp(text: String): Boolean {
        val process = processTextIntent(text)
        if (canHandle(process)) {
            return start(Intent.createChooser(process, null))
        }
        val define = Intent(ACTION_DEFINE).putExtra(Intent.EXTRA_TEXT, text)
        if (start(define)) return true
        // ONLINE fallback.
        return start(
            Intent(
                Intent.ACTION_VIEW,
                Uri.parse("https://www.google.com/search?q=" + Uri.encode("define $text"))
            )
        )
    }

    private fun translate(text: String, target: String?): Boolean {
        val translateApp = processTextIntent(text).setPackage(GOOGLE_TRANSLATE)
        if (canHandle(translateApp) && start(translateApp)) return true
        // ONLINE fallback.
        val tl = target ?: Locale.getDefault().language
        val url = "https://translate.google.com/?sl=auto&tl=" + Uri.encode(tl) +
            "&text=" + Uri.encode(text) + "&op=translate"
        return start(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

    private fun processTextIntent(text: String): Intent =
        Intent(Intent.ACTION_PROCESS_TEXT)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_PROCESS_TEXT, text)
            .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)

    /** PROCESS_TEXT handlers are visible thanks to the manifest's <queries>. */
    private fun canHandle(intent: Intent): Boolean {
        val pm = (activity ?: context)?.packageManager ?: return false
        val matches = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(
                intent,
                android.content.pm.PackageManager.ResolveInfoFlags.of(0)
            )
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(intent, 0)
        }
        return matches.isNotEmpty()
    }

    private fun start(intent: Intent): Boolean {
        val host = activity
        return try {
            if (host != null) {
                host.startActivity(intent)
            } else {
                val ctx = context ?: return false
                ctx.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    companion object {
        private const val ACTION_DEFINE = "android.intent.action.DEFINE"
        private const val GOOGLE_TRANSLATE = "com.google.android.apps.translate"
    }
}
