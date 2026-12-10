package com.kachaow.reader

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * On-device text recognition for scanned PDFs, channel `ka_chow_reader/ocr`
 * (same contract as the Apple Vision plugin on iOS/macOS).
 *
 * Dart sends raw BGRA8888 pixels from pdfium; read as little-endian ints
 * those are exactly Android's ARGB_8888 colour ints, so the bitmap is built
 * without a per-pixel swap. ML Kit's bundled Latin recognizer covers
 * English, Turkish and the other Latin-script languages offline. Results
 * are lines with word boxes, normalized to 0–1 with a top-left origin.
 */
class OcrPlugin : FlutterPlugin, MethodCallHandler {
    private var channel: MethodChannel? = null
    private var recognizer: TextRecognizer? = null
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "ka_chow_reader/ocr").also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        recognizer?.close()
        recognizer = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "isAvailable" -> result.success(true)
            "recognize" -> recognize(call, result)
            else -> result.notImplemented()
        }
    }

    private fun recognize(call: MethodCall, result: Result) {
        val pixels = call.argument<ByteArray>("pixels")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        if (pixels == null || width <= 0 || height <= 0 || pixels.size < width * height * 4) {
            result.error("bad_args", "Expected BGRA pixels, width and height", null)
            return
        }
        executor.execute {
            val bitmap: Bitmap
            try {
                val ints = IntArray(width * height)
                ByteBuffer.wrap(pixels).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer().get(ints)
                bitmap = Bitmap.createBitmap(ints, width, height, Bitmap.Config.ARGB_8888)
            } catch (e: Throwable) {
                mainHandler.post { result.error("ocr_failed", e.message, null) }
                return@execute
            }
            val client = recognizer
                ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS).also {
                    recognizer = it
                }
            client.process(InputImage.fromBitmap(bitmap, 0))
                .addOnSuccessListener { text ->
                    val w = width.toDouble()
                    val h = height.toDouble()
                    val lines = ArrayList<Map<String, Any>>()
                    for (block in text.textBlocks) {
                        for (line in block.lines) {
                            val box = line.boundingBox ?: continue
                            val words = ArrayList<Map<String, Any>>()
                            for (element in line.elements) {
                                val eb = element.boundingBox ?: continue
                                words.add(
                                    mapOf(
                                        "text" to element.text,
                                        "left" to eb.left / w,
                                        "top" to eb.top / h,
                                        "right" to eb.right / w,
                                        "bottom" to eb.bottom / h,
                                    )
                                )
                            }
                            lines.add(
                                mapOf(
                                    "text" to line.text,
                                    "left" to box.left / w,
                                    "top" to box.top / h,
                                    "right" to box.right / w,
                                    "bottom" to box.bottom / h,
                                    "words" to words,
                                )
                            )
                        }
                    }
                    bitmap.recycle()
                    mainHandler.post { result.success(lines) }
                }
                .addOnFailureListener { e ->
                    bitmap.recycle()
                    mainHandler.post { result.error("ocr_failed", e.message, null) }
                }
        }
    }
}
