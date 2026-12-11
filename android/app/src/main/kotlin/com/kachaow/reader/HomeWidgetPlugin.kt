package com.kachaow.reader

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * `kachaow/home_widget` on Android: feeds the reading widget
 * ([ReadingWidgetProvider]) and hands its taps to Dart
 * (`lib/features/home_widget/`).
 *
 *  * `update` stores the Dart snapshot (and a cover thumbnail) and redraws
 *    every placed widget.
 *  * Taps go through [WidgetLaunchActivity], which queues the link in
 *    [ReadingWidgetStore]; Dart drains it with `takePendingLink` and is
 *    nudged with `linkAvailable` while running, so a cold start and a tap
 *    while running take the same path. The iOS twin is
 *    ios/Runner/HomeWidgetPlugin.swift.
 */
class HomeWidgetPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var io: ExecutorService? = null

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
        val ctx = context
        when (call.method) {
            "update" -> {
                val json = call.argument<String>("json")
                val executor = io
                if (ctx == null || json == null || executor == null) {
                    result.success(false)
                    return
                }
                val bookId = call.argument<String>("bookId")
                val coverPath = call.argument<String>("coverPath")
                try {
                    executor.execute {
                        val ok = ReadingWidgetStore.save(ctx, json, bookId, coverPath)
                        if (ok) ReadingWidget.refresh(ctx)
                        main.post { result.success(ok) }
                    }
                } catch (_: RejectedExecutionException) {
                    result.success(false)
                }
            }
            "takePendingLink" ->
                result.success(ctx?.let { ReadingWidgetStore.takePendingLink(it) })
            else -> result.notImplemented()
        }
    }

    companion object {
        const val CHANNEL = "kachaow/home_widget"

        private val main = Handler(Looper.getMainLooper())

        /** Attached instances (main thread only). */
        private val live = mutableSetOf<HomeWidgetPlugin>()

        /** Tells a running app's Dart that a widget tap is waiting. */
        fun notifyLink() {
            main.post {
                for (plugin in live) plugin.channel?.invokeMethod("linkAvailable", null)
            }
        }
    }
}
