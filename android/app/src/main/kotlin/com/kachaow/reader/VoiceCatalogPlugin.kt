package com.kachaow.reader

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.speech.tts.TextToSpeech
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Voice catalog helpers that don't belong in the speaking plugin: opening
 * the system's text-to-speech settings (where Google's voice data is
 * installed) and answering Personal Voice queries (an Apple-only feature).
 * Channel: `ka_chow_reader/voices`. Voice listing on Android stays in
 * TtsPlugin.getVoices, which owns the TextToSpeech instance.
 */
class VoiceCatalogPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/voices")
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "personalVoiceStatus", "requestPersonalVoice" -> result.success("unsupported")
            "openVoiceSettings" -> result.success(openTtsSettings())
            else -> result.notImplemented()
        }
    }

    /** TTS settings first; the "install voice data" flow as a fallback. */
    private fun openTtsSettings(): Boolean {
        val ctx = context ?: return false
        val intents = listOf(
            Intent("com.android.settings.TTS_SETTINGS"),
            Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA),
        )
        for (intent in intents) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                ctx.startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }
}
