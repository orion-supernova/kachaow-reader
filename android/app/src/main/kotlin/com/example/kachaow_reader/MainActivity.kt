package com.example.kachaow_reader

import android.content.Intent
import android.os.Bundle
import com.kachaow.reader.IncomingFilesPlugin
import com.kachaow.reader.OcrPlugin
import com.kachaow.reader.ListenMediaPlugin
import com.kachaow.reader.LookupPlugin
import com.kachaow.reader.TtsPlugin
import com.kachaow.reader.VoiceCatalogPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    /** Books shared to / opened with Ka-Chaow from other apps. */
    private val incomingFiles = IncomingFilesPlugin()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(TtsPlugin())
        flutterEngine.plugins.add(OcrPlugin())
        flutterEngine.plugins.add(LookupPlugin())
        flutterEngine.plugins.add(ListenMediaPlugin())
        flutterEngine.plugins.add(VoiceCatalogPlugin())
        flutterEngine.plugins.add(incomingFiles)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Cold start from "Open with" / Share. Not on a restore (the intent
        // is replayed then) nor a relaunch from Recents (same stale intent).
        val fromHistory =
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !fromHistory) {
            incomingFiles.handleIntent(this, intent)
        }
    }

    // Already running (launchMode singleTask): the same instance and engine
    // get the new file, rather than a second copy of the app.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        incomingFiles.handleIntent(this, intent)
    }
}
