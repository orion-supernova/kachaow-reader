package com.kachaow.reader

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Shared state between the Flutter-facing [ListenMediaPlugin] and the
 * [ListenPlaybackService] (media session + notification). Everything runs
 * on the main thread.
 */
object ListenMediaHub {
    /** The latest Listen snapshot from Dart (see ListenSnapshot.toMap). */
    var state: Map<String, Any?> = emptyMap()

    /** Localized button labels from Dart (see ListenLabels.toMap). */
    var labels: Map<String, String> = emptyMap()

    /** True between Dart's `start` and `stop`. */
    var active = false

    /** Delivers a command to Dart (set while an engine is attached). */
    var commandSink: ((String) -> Unit)? = null

    /** The running service listens here for state changes. */
    var onStateChanged: (() -> Unit)? = null

    fun send(command: String) {
        commandSink?.invoke(command)
    }

    fun label(key: String, fallback: String): String = labels[key] ?: fallback
}

/**
 * `ka_chow_reader/media` on Android: the Listen-mode media session and its
 * ongoing notification (the Android counterpart of the iOS Live Activity).
 *
 * Native rather than audio_service: playback is the in-process TextToSpeech
 * engine driven by the Dart narrator, so all this needs is a MediaSession, a
 * MediaStyle notification and a mediaPlayback foreground service — no
 * separate audio handler isolate, no replacement FlutterActivity, and full
 * control over custom actions (sleep timer ±, speed) that audio_service's
 * model doesn't cover well.
 */
class ListenMediaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/media").also {
            it.setMethodCallHandler(this)
        }
        ListenMediaHub.commandSink = { command ->
            main.post {
                channel?.invokeMethod("onCommand", mapOf("command" to command))
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        ListenMediaHub.commandSink = null
        // The engine (and the narrator with it) is gone: end the session.
        stopService()
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                @Suppress("UNCHECKED_CAST")
                val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                @Suppress("UNCHECKED_CAST")
                ListenMediaHub.labels = (args["labels"] as? Map<String, String>) ?: emptyMap()
                ListenMediaHub.state = args
                ListenMediaHub.active = true
                ensureService()
                ListenMediaHub.onStateChanged?.invoke()
                result.success(true)
            }
            "update" -> {
                @Suppress("UNCHECKED_CAST")
                val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                ListenMediaHub.state = args
                if (ListenMediaHub.active) {
                    // Playback (re)starting needs the service in the
                    // foreground; ensureService is a no-op when running.
                    if (args["isPlaying"] == true) ensureService()
                    ListenMediaHub.onStateChanged?.invoke()
                }
                result.success(true)
            }
            "stop" -> {
                stopService()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun ensureService() {
        val ctx = context ?: return
        if (ListenPlaybackService.running) return
        val intent = Intent(ctx, ListenPlaybackService::class.java)
        try {
            if (ListenMediaHub.state["isPlaying"] == true && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                intent.putExtra(ListenPlaybackService.EXTRA_FOREGROUND, true)
                ctx.startForegroundService(intent)
            } else {
                ctx.startService(intent)
            }
        } catch (e: Exception) {
            // Background start restrictions (Android 12+): the session comes
            // up the next time the app is in front.
            Log.w("ListenMedia", "Could not start the playback service: $e")
        }
    }

    private fun stopService() {
        ListenMediaHub.active = false
        ListenMediaHub.state = emptyMap()
        val ctx = context ?: return
        if (ListenPlaybackService.running) {
            ctx.stopService(Intent(ctx, ListenPlaybackService::class.java))
        }
    }
}
