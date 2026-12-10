package com.kachaow.reader

import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/** Android implementation of TTS using the TextToSpeech API. */
class TtsPlugin : FlutterPlugin, MethodCallHandler, TextToSpeech.OnInitListener {
    private var channel: MethodChannel? = null
    private var tts: TextToSpeech? = null
    private var context: Context? = null
    private var isInitialized = false
    private var isSpeaking = false
    private var pendingResult: Result? = null
    private var defaultLanguage: Locale = Locale.getDefault()
    private var defaultRate = 1.0f
    private var defaultPitch = 1.0f
    private var defaultVolume = 1.0f
    private var defaultVoiceName: String? = null
    private var currentText: String = ""
    private var availableVoices: Set<Voice> = emptySet()

    // utteranceId -> Dart requestId. Events echo it so the narrator can drop
    // events from superseded requests (same contract as iOS). Written on the
    // main thread, read on the TTS engine's thread.
    private val utteranceRequestIds = ConcurrentHashMap<String, Int>()

    // Channel calls must run on the main thread; UtteranceProgressListener
    // callbacks arrive on the TTS engine's thread.
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/tts")
        channel?.setMethodCallHandler(this)
        tts = TextToSpeech(context, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        teardown()
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            isInitialized = true
            availableVoices = tts?.voices ?: emptySet()
            tts?.setOnUtteranceProgressListener(utteranceProgressListener)
            Log.d("TtsPlugin", "TTS initialized successfully")
            pendingResult?.success(true)
            pendingResult = null
        } else {
            Log.e("TtsPlugin", "TTS initialization failed")
            pendingResult?.error("TTS_INIT_FAILED", "TextToSpeech initialization failed", null)
            pendingResult = null
        }
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "initialize" -> initialize(result)
            "speak" -> speak(call, result)
            "stop" -> stop(result)
            "pause" -> pause(result)
            "resume" -> resume(result)
            "setLanguage" -> setLanguage(call, result)
            "setVoice" -> setVoice(call, result)
            "getAvailableLanguages" -> getAvailableLanguages(result)
            "getVoices" -> getVoices(call, result)
            "setSpeechRate" -> setSpeechRate(call, result)
            "setPitch" -> setPitch(call, result)
            "setVolume" -> setVolume(call, result)
            "shutdown" -> shutdown(result)
            "isSpeaking" -> result.success(isSpeaking)
            else -> result.notImplemented()
        }
    }

    private fun initialize(result: Result) {
        if (isInitialized) {
            result.success(true)
        } else {
            pendingResult = result
            // TTS is initializing, result will be sent in onInit
        }
    }

    private fun speak(call: MethodCall, result: Result) {
        if (!isInitialized || tts == null) {
            result.error("TTS_NOT_READY", "TextToSpeech not initialized", null)
            return
        }

        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val text = args["text"] as? String ?: ""

        if (text.isEmpty()) {
            result.error("INVALID_TEXT", "Text cannot be empty", null)
            return
        }

        // Stop any current speech
        tts?.stop()

        // Language
        val language = args["language"] as? String
        if (language != null) {
            val locale = Locale.forLanguageTag(language)
            val langResult = tts?.setLanguage(locale)
            if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
                Log.w("TtsPlugin", "Language not supported: $language")
            }
        }

        // Speech rate
        val rate = args["rate"] as? Double ?: defaultRate.toDouble()
        tts?.setSpeechRate(rate.toFloat())

        // Voice (overrides the language's default voice)
        val voiceId = args["voiceId"] as? String
        if (voiceId != null) {
            availableVoices.find { it.name == voiceId }?.let { tts?.voice = it }
        }

        // Pitch
        val pitch = args["pitch"] as? Double ?: defaultPitch.toDouble()
        tts?.setPitch(pitch.toFloat())

        val params = Bundle()
        val volume = args["volume"] as? Double ?: defaultVolume.toDouble()
        params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume.toFloat())

        val utteranceId = UUID.randomUUID().toString()
        utteranceRequestIds.clear()
        (args["requestId"] as? Number)?.let { utteranceRequestIds[utteranceId] = it.toInt() }

        isSpeaking = true
        currentText = text
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)

        result.success(true)
    }

    private fun stop(result: Result) {
        tts?.stop()
        utteranceRequestIds.clear()
        isSpeaking = false
        result.success(true)
    }

    private fun pause(result: Result) {
        // Android TTS has no native pause/resume; the Dart side restarts the
        // sentence on resume, so a stop is the closest match.
        tts?.stop()
        isSpeaking = false
        result.success(true)
    }

    private fun resume(result: Result) {
        // Simplified resume - the Dart side restarts the current sentence.
        result.success(true)
    }

    private fun setLanguage(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val language = args["language"] as? String

        if (language == null) {
            result.error("INVALID_ARGS", "Missing language parameter", null)
            return
        }

        val locale = Locale.forLanguageTag(language)
        val langResult = tts?.setLanguage(locale)

        if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
            result.error("LANGUAGE_NOT_SUPPORTED", "Language not supported: $language", null)
        } else {
            defaultLanguage = locale
            result.success(true)
        }
    }

    private fun setVoice(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val voiceName = args["voiceId"] as? String

        if (voiceName == null) {
            result.error("INVALID_ARGS", "Missing voiceId parameter", null)
            return
        }

        val voice = availableVoices.find { it.name == voiceName }
        if (voice != null) {
            defaultVoiceName = voiceName
            tts?.voice = voice
            result.success(true)
        } else {
            result.error("VOICE_NOT_FOUND", "Voice not found: $voiceName", null)
        }
    }

    private fun getAvailableLanguages(result: Result) {
        result.success(availableVoices.map { it.locale.toLanguageTag() }.distinct())
    }

    private fun getVoices(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val language = args["language"] as? String

        val voices = availableVoices.filter { voice ->
            (language == null || voice.locale.toLanguageTag().startsWith(language)) &&
                // Google TTS lists voices whose data isn't downloaded yet;
                // picking one would fail offline.
                !(voice.features?.contains("notInstalled") ?: false)
        }.map { voice ->
            mapOf(
                "id" to voice.name, // Use name as ID since Android doesn't have stable IDs
                "name" to voice.name,
                "language" to voice.locale.toLanguageTag(),
                "locale" to voice.locale.toLanguageTag(),
                "isNetwork" to voice.isNetworkConnectionRequired,
                "gender" to "unknown",
                // Same tiers as iOS so the voice list ranks them alike.
                "quality" to when {
                    voice.quality >= Voice.QUALITY_VERY_HIGH -> "premium"
                    voice.quality >= Voice.QUALITY_HIGH -> "enhanced"
                    else -> "default"
                }
            )
        }

        result.success(voices)
    }

    private fun setSpeechRate(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val rate = args["rate"] as? Double ?: 1.0
        defaultRate = rate.toFloat()
        tts?.setSpeechRate(rate.toFloat())
        result.success(true)
    }

    private fun setPitch(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val pitch = args["pitch"] as? Double ?: 1.0
        defaultPitch = pitch.toFloat()
        tts?.setPitch(pitch.toFloat())
        result.success(true)
    }

    private fun setVolume(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        val volume = args["volume"] as? Double ?: 1.0
        defaultVolume = volume.toFloat()
        // Applied per-utterance via KEY_PARAM_VOLUME in speak().
        result.success(true)
    }

    private fun shutdown(result: Result) {
        teardown()
        result.success(true)
    }

    private fun teardown() {
        tts?.stop()
        utteranceRequestIds.clear()
        tts?.shutdown()
        tts = null
        isInitialized = false
        isSpeaking = false
    }

    private fun invokeOnMain(method: String, arguments: Any?) {
        mainHandler.post { channel?.invokeMethod(method, arguments) }
    }

    private fun eventArgs(utteranceId: String?, extra: Map<String, Any> = emptyMap()): Map<String, Any> {
        val requestId = utteranceId?.let { utteranceRequestIds[it] }
        return if (requestId == null) extra else extra + ("requestId" to requestId)
    }

    private val utteranceProgressListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) {
            isSpeaking = true
            invokeOnMain("onStart", eventArgs(utteranceId))
        }

        override fun onDone(utteranceId: String) {
            isSpeaking = false
            val args = eventArgs(utteranceId)
            utteranceRequestIds.remove(utteranceId)
            invokeOnMain("onFinish", args)
        }

        override fun onRangeStart(utteranceId: String, start: Int, end: Int, frame: Int) {
            // Word boundaries drive the reading highlight, mirroring iOS's
            // willSpeakRangeOfSpeechString.
            invokeOnMain(
                "onWordBoundary",
                eventArgs(utteranceId, mapOf("start" to start, "end" to end, "text" to currentText))
            )
        }

        override fun onStop(utteranceId: String, interrupted: Boolean) {
            // Dart-initiated stop / flush: event-silent, like iOS didCancel.
            utteranceRequestIds.remove(utteranceId)
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String) {
            isSpeaking = false
            utteranceRequestIds.remove(utteranceId)
            invokeOnMain("onError", utteranceId)
        }

        override fun onError(utteranceId: String, errorCode: Int) {
            isSpeaking = false
            utteranceRequestIds.remove(utteranceId)
            invokeOnMain("onError", "$utteranceId ($errorCode)")
        }
    }
}
