package com.kachaow.reader

import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.SystemInstruction
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Ask about the book (`ka_chow_reader/ask`) on Gemini Nano through the
 * ML Kit GenAI Prompt API, on devices whose AICore offers it. Same contract
 * as ios/Runner/AskPlugin.swift (the Dart side owns the spoiler-safe
 * context, the prompts and the engine choice):
 *
 *  * `availability` → {platform: "android",
 *      onDevice: {status, contextSize}, privateCloud: {status: "unsupported"}}.
 *    A supported model that isn't downloaded yet starts downloading and
 *    reports `notReady`.
 *  * `generate` {id, engine, instructions, prompt, maxTokens, stream} →
 *    String, with `partial` {id, text} calls while it streams.
 *  * `cancel` {id}.
 *
 * The library needs API 26; the app's minSdk is lower, so everything that
 * touches it lives in [Nano], only created on API 26 and up (the manifest
 * overrides the library's minSdk for that reason).
 */
class AskPlugin : FlutterPlugin, MethodCallHandler {
    private var channel: MethodChannel? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val jobs = mutableMapOf<String, Job>()
    private var nano: Any? = null // Nano, typed loosely for old APIs

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/ask").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        scope.cancel()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) (nano as? Nano)?.close()
        nano = null
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun nano(): Nano = (nano as? Nano) ?: Nano(scope).also { nano = it }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "availability" -> availability(result)
            "generate" -> generate(call, result)
            "cancel" -> {
                call.argument<String>("id")?.let { jobs.remove(it)?.cancel() }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun unsupported() = mapOf("status" to "unsupported", "contextSize" to 0)

    private fun availability(result: Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(
                mapOf(
                    "platform" to "android",
                    "onDevice" to unsupported(),
                    "privateCloud" to unsupported(),
                ),
            )
            return
        }
        scope.launch {
            val onDevice = try {
                nano().status()
            } catch (e: Throwable) {
                unsupported()
            }
            result.success(
                mapOf(
                    "platform" to "android",
                    "onDevice" to onDevice,
                    "privateCloud" to unsupported(),
                ),
            )
        }
    }

    private fun generate(call: MethodCall, result: Result) {
        val id = call.argument<String>("id")
        val prompt = call.argument<String>("prompt")
        if (id == null || prompt.isNullOrEmpty()) {
            result.error("failed", "Missing arguments", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            call.argument<String>("engine") != "onDevice"
        ) {
            result.error("unavailable", "Gemini Nano is not available", null)
            return
        }
        val instructions = call.argument<String>("instructions")
        val maxTokens = call.argument<Int>("maxTokens") ?: 450
        val stream = call.argument<Boolean>("stream") ?: false
        jobs[id] = scope.launch {
            try {
                val text = nano().generate(instructions, prompt, maxTokens) { partial ->
                    if (stream) {
                        mainHandler.post {
                            channel?.invokeMethod("partial", mapOf("id" to id, "text" to partial))
                        }
                    }
                }
                result.success(text.trim())
            } catch (e: CancellationException) {
                result.error("cancelled", "Cancelled", null)
            } catch (e: GenAiException) {
                result.error(code(e), e.message, null)
            } catch (e: Throwable) {
                result.error("failed", e.message, null)
            } finally {
                jobs.remove(id)
            }
        }
    }

    private fun code(e: GenAiException): String = when (e.errorCode) {
        GenAiException.ErrorCode.REQUEST_TOO_LARGE -> "context"
        GenAiException.ErrorCode.CANCELLED -> "cancelled"
        GenAiException.ErrorCode.BUSY,
        GenAiException.ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED,
        GenAiException.ErrorCode.BACKGROUND_USE_BLOCKED -> "busy"
        GenAiException.ErrorCode.NOT_AVAILABLE,
        GenAiException.ErrorCode.NOT_SUPPORTED,
        GenAiException.ErrorCode.FEATURE_NOT_FOUND,
        GenAiException.ErrorCode.AICORE_INCOMPATIBLE,
        GenAiException.ErrorCode.NEEDS_SYSTEM_UPDATE,
        GenAiException.ErrorCode.NOT_ENOUGH_DISK_SPACE -> "unavailable"
        else -> "failed"
    }
}

/** Gemini Nano through ML Kit GenAI (API 26+ only). */
@RequiresApi(Build.VERSION_CODES.O)
private class Nano(private val scope: CoroutineScope) {
    private val model: GenerativeModel = Generation.getClient()
    private var downloading = false

    suspend fun status(): Map<String, Any> {
        return when (model.checkStatus()) {
            FeatureStatus.AVAILABLE -> mapOf(
                "status" to "available",
                "contextSize" to (runCatching { model.getTokenLimit() }.getOrNull() ?: 4000),
            )
            FeatureStatus.DOWNLOADABLE -> {
                if (!downloading) {
                    downloading = true
                    scope.launch { download() }
                }
                mapOf("status" to "notReady", "contextSize" to 0)
            }
            FeatureStatus.DOWNLOADING -> mapOf("status" to "notReady", "contextSize" to 0)
            else -> mapOf("status" to "unsupported", "contextSize" to 0)
        }
    }

    /** Fetches the model in the background; the next check finds it. */
    private suspend fun download() {
        try {
            model.download().collect { s ->
                if (s is DownloadStatus.DownloadCompleted || s is DownloadStatus.DownloadFailed) {
                    downloading = false
                }
            }
        } catch (e: Throwable) {
            downloading = false
        }
    }

    suspend fun generate(
        instructions: String?,
        prompt: String,
        maxTokens: Int,
        onPartial: (String) -> Unit,
    ): String {
        val system = !instructions.isNullOrBlank() &&
            runCatching { model.isSystemPromptAvailable() }.getOrDefault(false)
        val text = if (!instructions.isNullOrBlank() && !system) {
            "$instructions\n\n$prompt"
        } else {
            prompt
        }
        val request = if (system) {
            generateContentRequest(SystemInstruction(instructions!!), TextPart(text)) {
                temperature = 0.4f
                maxOutputTokens = maxTokens
            }
        } else {
            generateContentRequest(TextPart(text)) {
                temperature = 0.4f
                maxOutputTokens = maxTokens
            }
        }
        val full = StringBuilder()
        var lastSent = 0L
        model.generateContentStream(request).collect { chunk ->
            full.append(chunk.candidates.firstOrNull()?.text ?: "")
            val now = System.currentTimeMillis()
            if (now - lastSent > 80) {
                lastSent = now
                onPartial(full.toString())
            }
        }
        onPartial(full.toString())
        return full.toString()
    }

    fun close() = model.close()
}
