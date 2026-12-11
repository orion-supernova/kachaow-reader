package com.example.kachaow_reader

import com.kachaow.reader.AskPlugin
import com.kachaow.reader.ExportFolderPlugin
import com.kachaow.reader.HomeWidgetPlugin
import com.kachaow.reader.IncomingFilesPlugin
import com.kachaow.reader.OcrPlugin
import com.kachaow.reader.ListenMediaPlugin
import com.kachaow.reader.LookupPlugin
import com.kachaow.reader.TtsPlugin
import com.kachaow.reader.VoiceCatalogPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(TtsPlugin())
        flutterEngine.plugins.add(OcrPlugin())
        flutterEngine.plugins.add(LookupPlugin())
        flutterEngine.plugins.add(ListenMediaPlugin())
        flutterEngine.plugins.add(VoiceCatalogPlugin())
        // Books shared to / opened with Ka-Chaow from other apps; they
        // arrive through ImportActivity, not this activity's intents.
        flutterEngine.plugins.add(IncomingFilesPlugin())
        // Highlights export: the remembered Obsidian folder (SAF tree).
        flutterEngine.plugins.add(ExportFolderPlugin())
        // Home-screen reading widget: snapshot in, taps out.
        flutterEngine.plugins.add(HomeWidgetPlugin())
        // Ask about the book: Gemini Nano on device, where available.
        flutterEngine.plugins.add(AskPlugin())
    }
}
