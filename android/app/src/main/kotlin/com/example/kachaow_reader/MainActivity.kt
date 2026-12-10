package com.example.kachaow_reader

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
    }
}
