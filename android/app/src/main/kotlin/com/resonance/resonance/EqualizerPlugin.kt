package com.resonance.resonance

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.ln
import kotlin.math.sqrt

/**
 * Audio engine effects.
 *
 * Android 9+ : DynamicsProcessing → any number of EQ bands (we use 10),
 *              preamp, single-band compressor ("leveler") and a limiter.
 * Older      : the device's fixed-band Equalizer, with our 10-band curve
 *              interpolated onto whatever bands the device has.
 * Both       : LoudnessEnhancer ("amp") and Virtualizer.
 */
class EqualizerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var channel: MethodChannel
    private lateinit var audio: AudioManager
    private val main = Handler(Looper.getMainLooper())

    private var dp: DynamicsProcessing? = null
    private var legacy: Equalizer? = null
    private var amp: LoudnessEnhancer? = null
    private var virtualizer: Virtualizer? = null

    private var freqs = floatArrayOf()
    private var gains = floatArrayOf()
    private var preampDb = 0f
    private var leveler = false
    private var enabled = true
    private var lastRoute = ""

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>?) = notifyRoute()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>?) = notifyRoute()
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        audio = binding.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        channel = MethodChannel(binding.binaryMessenger, "com.resonance/equalizer")
        channel.setMethodCallHandler(this)
        try { audio.registerAudioDeviceCallback(deviceCallback, main) } catch (_: Exception) {}
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        try { audio.unregisterAudioDeviceCallback(deviceCallback) } catch (_: Exception) {}
        release()
    }

    private fun notifyRoute() {
        val r = route()
        if (r == lastRoute) return
        lastRoute = r
        try { channel.invokeMethod("routeChanged", r) } catch (_: Exception) {}
    }

    private fun route(): String {
        val outs = try { audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS) } catch (_: Exception) { emptyArray<AudioDeviceInfo>() }
        val types = outs.map { it.type }.toSet()
        val bt = mutableListOf(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO)
        if (Build.VERSION.SDK_INT >= 31) bt.addAll(listOf(AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER))
        return when {
            bt.any { it in types } -> "bluetooth"
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES in types ||
                AudioDeviceInfo.TYPE_WIRED_HEADSET in types -> "wired"
            AudioDeviceInfo.TYPE_USB_HEADSET in types ||
                AudioDeviceInfo.TYPE_USB_DEVICE in types -> "usb"
            else -> "speaker"
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "init" -> result.success(init(call))
                "setCurve" -> {
                    gains = (call.argument<List<Double>>("gains") ?: emptyList())
                        .map { it.toFloat() }.toFloatArray()
                    preampDb = (call.argument<Double>("preamp") ?: 0.0).toFloat()
                    applyCurve()
                    result.success(null)
                }
                "setEnabled" -> {
                    enabled = call.argument<Boolean>("enabled") ?: true
                    dp?.enabled = enabled
                    legacy?.enabled = enabled
                    amp?.enabled = enabled && (amp?.targetGain ?: 0f) > 0f
                    virtualizer?.enabled = enabled && (virtualizer?.roundedStrength?.toInt() ?: 0) > 0
                    result.success(null)
                }
                "setLeveler" -> {
                    leveler = call.argument<Boolean>("enabled") ?: false
                    applyLeveler()
                    result.success(leveler && dp != null)
                }
                "setAmp" -> {
                    val mb = call.argument<Int>("gain") ?: 0
                    amp?.setTargetGain(mb)
                    amp?.enabled = enabled && mb > 0
                    result.success(null)
                }
                "setVirtualizer" -> {
                    val s = call.argument<Int>("strength") ?: 0
                    virtualizer?.setStrength(s.coerceIn(0, 1000).toShort())
                    virtualizer?.enabled = enabled && s > 0
                    result.success(null)
                }
                "getRoute" -> {
                    lastRoute = route()
                    result.success(lastRoute)
                }
                "release" -> {
                    release()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("EQ", e.message, null)
        }
    }

    private fun init(call: MethodCall): Map<String, Any> {
        val sessionId = call.argument<Int>("sessionId") ?: 0
        freqs = (call.argument<List<Double>>("freqs") ?: emptyList()).map { it.toFloat() }.toFloatArray()
        gains = FloatArray(freqs.size)
        release()

        var engine = "none"
        if (Build.VERSION.SDK_INT >= 28 && freqs.isNotEmpty()) {
            try {
                val cfg = DynamicsProcessing.Config.Builder(
                    DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                    2,
                    true, freqs.size,
                    true, 1,
                    false, 0,
                    true
                ).setPreferredFrameDuration(10f).build()
                dp = DynamicsProcessing(0, sessionId, cfg).apply { enabled = this@EqualizerPlugin.enabled }
                engine = "dynamics"
            } catch (e: Exception) {
                dp = null
            }
        }
        if (dp == null) {
            try {
                legacy = Equalizer(0, sessionId).apply { enabled = this@EqualizerPlugin.enabled }
                engine = "legacy"
            } catch (_: Exception) {
                legacy = null
            }
        }
        try { amp = LoudnessEnhancer(sessionId).apply { enabled = false } } catch (_: Exception) {}
        try { virtualizer = Virtualizer(0, sessionId).apply { enabled = false } } catch (_: Exception) {}

        applyCurve()
        applyLeveler()
        applyLimiter()

        val legacyBands = legacy?.let { eq ->
            (0 until eq.numberOfBands).map { eq.getCenterFreq(it.toShort()) / 1000 }
        } ?: emptyList()
        return mapOf(
            "engine" to engine,
            "deviceBands" to legacyBands,
            "route" to route().also { lastRoute = it },
        )
    }

    private fun applyCurve() {
        val d = dp
        if (d != null && Build.VERSION.SDK_INT >= 28) {
            val n = freqs.size
            val eq = DynamicsProcessing.Eq(true, true, n)
            for (i in 0 until n) {
                val cutoff = if (i < n - 1) sqrt(freqs[i] * freqs[i + 1]) else 20000f
                val band = eq.getBand(i)
                band.isEnabled = true
                band.cutoffFrequency = cutoff
                band.gain = gains.getOrElse(i) { 0f }
            }
            d.setPreEqAllChannelsTo(eq)
            d.setInputGainAllChannelsTo(preampDb)
            return
        }
        val eq = legacy ?: return
        val range = eq.bandLevelRange
        for (b in 0 until eq.numberOfBands) {
            val center = eq.getCenterFreq(b.toShort()) / 1000f
            val db = interpolate(center) + preampDb
            val mb = (db * 100).toInt().coerceIn(range[0].toInt(), range[1].toInt())
            eq.setBandLevel(b.toShort(), mb.toShort())
        }
    }

    private fun interpolate(hz: Float): Float {
        if (freqs.isEmpty()) return 0f
        if (hz <= freqs.first()) return gains.first()
        if (hz >= freqs.last()) return gains.last()
        for (i in 0 until freqs.size - 1) {
            val a = freqs[i]; val b = freqs[i + 1]
            if (hz in a..b) {
                val t = ((ln(hz) - ln(a)) / (ln(b) - ln(a)))
                return gains[i] + (gains[i + 1] - gains[i]) * t
            }
        }
        return 0f
    }

    private fun applyLeveler() {
        val d = dp ?: return
        if (Build.VERSION.SDK_INT < 28) return
        val mbc = DynamicsProcessing.Mbc(true, leveler, 1)
        mbc.setBand(
            0,
            DynamicsProcessing.MbcBand(
                leveler, 20000f,
                5f, 120f,
                3f, -28f, 8f,
                -90f, 1f,
                0f, if (leveler) 9f else 0f
            )
        )
        d.setMbcAllChannelsTo(mbc)
    }

    private fun applyLimiter() {
        val d = dp ?: return
        if (Build.VERSION.SDK_INT < 28) return
        d.setLimiterAllChannelsTo(
            DynamicsProcessing.Limiter(true, true, 0, 1f, 60f, 10f, -1f, 0f)
        )
    }

    private fun release() {
        safe { dp?.release() }
        safe { legacy?.release() }
        safe { amp?.release() }
        safe { virtualizer?.release() }
        dp = null
        legacy = null
        amp = null
        virtualizer = null
    }

    private inline fun safe(block: () -> Unit) {
        try { block() } catch (_: Exception) {}
    }
}
