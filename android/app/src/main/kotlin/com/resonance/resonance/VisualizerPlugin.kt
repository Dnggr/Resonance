package com.resonance.resonance

import android.media.audiofx.Visualizer
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max
import kotlin.math.min

/**
 * Live waveform + FFT of Resonance's own playback (its audio session only),
 * for the Now Playing visualizer. Needs RECORD_AUDIO; [start] returns false
 * when Android refuses, and Dart falls back to the loudness envelope.
 */
class VisualizerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private lateinit var channel: MethodChannel
    private lateinit var events: EventChannel
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var viz: Visualizer? = null
    private var lastWave = ByteArray(0)

    private val listener = object : Visualizer.OnDataCaptureListener {
        override fun onWaveFormDataCapture(v: Visualizer?, wave: ByteArray?, rate: Int) {
            if (wave != null) lastWave = wave.copyOf()
        }

        override fun onFftDataCapture(v: Visualizer?, fft: ByteArray?, rate: Int) {
            if (fft == null) return
            val frame = mapOf("w" to lastWave, "f" to fft.copyOf())
            main.post { sink?.success(frame) }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "com.resonance/visualizer")
        channel.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "com.resonance/visualizer/frames")
        events.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stop()
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> result.success(start(call.argument<Int>("session") ?: 0))
            "stop" -> {
                stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun start(session: Int): Boolean {
        stop()
        if (session <= 0) return false
        return try {
            val v = Visualizer(session)
            v.enabled = false
            val range = Visualizer.getCaptureSizeRange()
            v.captureSize = max(range[0], min(1024, range[1]))
            viz = v
            val listening = v.setDataCaptureListener(
                listener, min(Visualizer.getMaxCaptureRate(), 20000), true, true)
            // Android can refuse without throwing; report it so Dart falls back.
            if (listening != Visualizer.SUCCESS || v.setEnabled(true) != Visualizer.SUCCESS) {
                stop()
                return false
            }
            true
        } catch (e: Throwable) {
            stop()
            false
        }
    }

    private fun stop() {
        val v = viz ?: return
        viz = null
        try { v.enabled = false } catch (_: Throwable) {}
        try { v.release() } catch (_: Throwable) {}
    }
}
