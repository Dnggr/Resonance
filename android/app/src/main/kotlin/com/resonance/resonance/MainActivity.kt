package com.resonance.resonance

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(EqualizerPlugin())
        flutterEngine.plugins.add(LibraryPlugin())
        flutterEngine.plugins.add(WidgetPlugin())
        flutterEngine.plugins.add(VisualizerPlugin())
    }
}
