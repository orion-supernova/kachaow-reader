package com.kachaow.reader

import android.content.Context
import android.os.Build
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.*

/** Android implementation of TTS using TextToSpeech API */
class TtsPlugin: FlutterPlugin, MethodCallHandler, TextToSpeech.OnInitListener {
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
    
    override fun onAttachedToEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/tts")
        channel?.setMethodCallHandler(this)
        initializeTts()
    }
    
    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        shutdown()
    }
    
    private fun initializeTts() {
        tts = TextToSpeech(context!!, this)
    }
    
    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            isInitialized = true
            availableVoices = tts?.voices ?: emptySet()
            // Set default values from shared preferences if needed
            Log.d("TtsPlugin", "TTS initialized successfully")
            if (pendingResult != null) {
                pendingResult?.success(true)
                pendingResult = null
            }
        } else {
            Log.e("TtsPlugin", "TTS initialization failed")
            if (pendingResult != null) {
                pendingResult?.error("TTS_INIT_FAILED", "TextToSpeech initialization failed", null)
                pendingResult = null
            }
        }
    }
    
    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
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
            "isSpeaking" -> result(isSpeaking)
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
        
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val text = args["text"] as? String ?: ""
        
        if (text.isEmpty()) {
            result.error("INVALID_TEXT", "Text cannot be empty", null)
            return
        }
        
        // Stop any current speech
        tts?.stop()
        
        val params = HashMap<String, String>()
        params[TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID] = UUID.randomUUID().toString()
        
        // Language
        val language = args["language"] as? String
        if (language != null) {
            val locale = Locale.forLanguageTag(language)
            val langResult = tts?.setLanguage(locale)
            if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
                Log.w("TtsPlugin", "Language not supported: $language")
            }
        }
        
        // Voice
        val voiceName = args["voiceId"] as? String
        if (voiceName != null) {
            val voice = availableVoices?.find { it.name == voiceName }
            if (voice != null) {
                // Note: Android doesn't support setting voice directly on utterance easily
                // We set it globally
            }
        }
        
        // Speech rate
        val rate = args["rate"] as? Double ?: defaultRate.toDouble()
        tts?.setSpeechRate(rate.toFloat())
        
        // Pitch
        val pitch = args["pitch"] as? Double ?: defaultPitch.toDouble()
        tts?.setPitch(pitch.toFloat())
        
        // Volume
        val volume = args["volume"] as? Double ?: defaultVolume.toDouble()
        // Volume is set per-utterance in newer Android versions
        
        isSpeaking = true
        
        val utteranceId = params[TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID]!!
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
        
        result.success(true)
    }
    
    private fun stop(result: Result) {
        tts?.stop()
        isSpeaking = false
        result.success(true)
    }
    
    private fun pause(result: Result) {
        // Android TTS doesn't support pause/resume natively before API 24
        // We'll stop and note the position for resume (simplified)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            tts?.stop()
            // Note: Real pause/resume would need more complex implementation
        }
        result.success(true)
    }
    
    private fun resume(result: Result) {
        // Simplified resume - would need to track position
        result.success(true)
    }
    
    private fun setLanguage(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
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
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val voiceName = args["voiceId"] as? String
        
        if (voiceName == null) {
            result.error("INVALID_ARGS", "Missing voiceId parameter", null)
            return
        }
        
        val voice = availableVoices?.find { it.name == voiceName }
        if (voice != null) {
            defaultVoiceName = voiceName
            // Set voice globally
            tts?.setVoice(voice)
            result.success(true)
        } else {
            result.error("VOICE_NOT_FOUND", "Voice not found: $voiceName", null)
        }
    }
    
    private fun getAvailableLanguages(result: Result) {
        val languages = availableVoices?.map { it.locale.toLanguageTag() }.distinct() ?: emptyList()
        result.success(languages)
    }
    
    private fun getVoices(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val language = args["language"] as? String
        
        val voices = availableVoices?.filter { voice ->
            language == null || voice.locale.toLanguageTag().startsWith(language)
        }.map { voice ->
            mapOf(
                "id" to voice.name,  // Use name as ID since Android doesn't have stable IDs
                "name" to voice.name,
                "language" to voice.locale.toLanguageTag(),
                "locale" to voice.locale.toLanguageTag(),
                "isNetwork" to false,
                "gender" to "unknown"
            )
        } ?: emptyList()
        
        result.success(voices)
    }
    
    private fun setSpeechRate(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val rate = args["rate"] as? Double ?: 1.0
        defaultRate = rate.toFloat()
        tts?.setSpeechRate(rate.toFloat())
        result.success(true)
    }
    
    private fun setPitch(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val pitch = args["pitch"] as? Double ?: 1.0
        defaultPitch = pitch.toFloat()
        tts?.setPitch(pitch.toFloat())
        result.success(true)
    }
    
    private fun setVolume(call: MethodCall, result: Result) {
        val args = call.arguments as? Map<String, Any> ?: emptyMap()
        val volume = args["volume"] as? Double ?: 1.0
        defaultVolume = volume.toFloat()
        // Volume is handled per-utterance in newer Android
        result.success(true)
    }
    
    private fun shutdown(result: Result) {
        tts?.shutdown()
        tts = null
        isInitialized = false
        isSpeaking = false
        result.success(true)
    }
    
    // Voice change listener
    private val utteranceProgressListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String) {
            isSpeaking = true
            channel?.invokeMethod("onStart", null)
        }
        
        override fun onDone(utteranceId: String) {
            isSpeaking = false
            channel?.invokeMethod("onFinish", null)
        }
        
        override fun onError(utteranceId: String) {
            isSpeaking = false
            channel?.invokeMethod("onError", utteranceId)
        }
    }
    
    private var availableVoices: Set<TextToSpeech.Voice>? = null
        private set
}