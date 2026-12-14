package com.resonance.resonance

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Reads real tags from Android's MediaStore, extracts embedded artwork and
 * computes waveform peaks. All heavy work runs off the main thread.
 */
class LibraryPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val io = Executors.newFixedThreadPool(2)
    private val waveIo = Executors.newSingleThreadExecutor()
    // Loudness decodes are long; keep them off the seek-bar waveform thread.
    private val envIo = Executors.newSingleThreadExecutor()
    // Only the latest asked-for song is decoded; older requests give up.
    @Volatile private var envWanted: String? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.resonance/library")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "query" -> runAsync(io, result) { queryTracks() }
            "artwork" -> {
                val path = call.argument<String>("path") ?: return result.success(null)
                val size = call.argument<Int>("size") ?: 512
                runAsync(io, result) { artwork(path, size) }
            }
            "envelope" -> {
                val path = call.argument<String>("path") ?: return result.success(null)
                val perSecond = call.argument<Int>("perSecond") ?: 10
                envWanted = path
                runAsync(envIo, result) { envelope(path, perSecond) }
            }
            "waveform" -> {
                val path = call.argument<String>("path") ?: return result.success(null)
                val buckets = call.argument<Int>("buckets") ?: 120
                runAsync(waveIo, result) { waveform(path, buckets) }
            }
            else -> result.notImplemented()
        }
    }

    private fun runAsync(
        pool: java.util.concurrent.ExecutorService,
        result: MethodChannel.Result,
        block: () -> Any?
    ) {
        pool.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Throwable) {
                main.post { result.error("LIBRARY", e.message, null) }
            }
        }
    }

    private fun queryTracks(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val cols = mutableListOf(
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.YEAR,
            MediaStore.Audio.Media.DATE_ADDED,
        )
        if (Build.VERSION.SDK_INT >= 30) cols.add(MediaStore.Audio.Media.GENRE)

        val cursor = context.contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            cols.toTypedArray(), null, null, null
        ) ?: return out

        cursor.use { c ->
            val iData = c.getColumnIndex(MediaStore.Audio.Media.DATA)
            val iTitle = c.getColumnIndex(MediaStore.Audio.Media.TITLE)
            val iArtist = c.getColumnIndex(MediaStore.Audio.Media.ARTIST)
            val iAlbum = c.getColumnIndex(MediaStore.Audio.Media.ALBUM)
            val iDur = c.getColumnIndex(MediaStore.Audio.Media.DURATION)
            val iTrack = c.getColumnIndex(MediaStore.Audio.Media.TRACK)
            val iYear = c.getColumnIndex(MediaStore.Audio.Media.YEAR)
            val iAdded = c.getColumnIndex(MediaStore.Audio.Media.DATE_ADDED)
            val iGenre = if (Build.VERSION.SDK_INT >= 30)
                c.getColumnIndex(MediaStore.Audio.Media.GENRE) else -1

            while (c.moveToNext()) {
                val path = if (iData >= 0) c.getString(iData) else null
                if (path.isNullOrEmpty()) continue
                out.add(
                    mapOf(
                        "path" to path,
                        "title" to clean(c, iTitle),
                        "artist" to clean(c, iArtist),
                        "album" to clean(c, iAlbum),
                        "genre" to if (iGenre >= 0) clean(c, iGenre) else null,
                        "durationMs" to if (iDur >= 0) c.getLong(iDur) else 0L,
                        "track" to if (iTrack >= 0) c.getInt(iTrack) % 1000 else 0,
                        "year" to if (iYear >= 0) c.getInt(iYear) else 0,
                        "dateAdded" to if (iAdded >= 0) c.getLong(iAdded) else 0L,
                    )
                )
            }
        }
        return out
    }

    private fun clean(c: android.database.Cursor, index: Int): String? {
        if (index < 0) return null
        val v = c.getString(index)?.trim()
        if (v.isNullOrEmpty() || v == "<unknown>") return null
        return v
    }

    private fun hash(text: String): String {
        val md = MessageDigest.getInstance("MD5").digest(text.toByteArray())
        return md.joinToString("") { "%02x".format(it) }
    }

    private fun artwork(path: String, size: Int): String? {
        val dir = File(context.cacheDir, "art").apply { mkdirs() }
        val file = File(path)
        val key = hash("$path|${file.lastModified()}|$size")
        val out = File(dir, "$key.jpg")
        if (out.exists()) return out.absolutePath
        val miss = File(dir, "$key.none")
        if (miss.exists()) return null

        val mmr = MediaMetadataRetriever()
        try {
            mmr.setDataSource(path)
            val bytes = mmr.embeddedPicture
            if (bytes == null) {
                miss.createNewFile()
                return null
            }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= size && bounds.outHeight / (sample * 2) >= size) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: run {
                miss.createNewFile()
                return null
            }
            val scaled = if (bmp.width > size) {
                val h = (bmp.height.toFloat() * size / bmp.width).toInt().coerceAtLeast(1)
                Bitmap.createScaledBitmap(bmp, size, h, true)
            } else bmp
            FileOutputStream(out).use { scaled.compress(Bitmap.CompressFormat.JPEG, 88, it) }
            if (scaled !== bmp) scaled.recycle()
            bmp.recycle()
            return out.absolutePath
        } catch (e: Exception) {
            return null
        } finally {
            try { mmr.release() } catch (_: Exception) {}
        }
    }

    /**
     * Samples the file at evenly spaced points: seek, decode a short window,
     * take its RMS. Cheap enough for low-end phones (no full decode).
     */
    private fun waveform(path: String, buckets: Int): List<Int>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    track = i; format = f; break
                }
            }
            if (track < 0 || format == null) return null
            extractor.selectTrack(track)
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION))
                format.getLong(MediaFormat.KEY_DURATION) else 0L
            if (durationUs <= 0) return null

            val mime = format.getString(MediaFormat.KEY_MIME)!!
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val levels = DoubleArray(buckets)
            val info = MediaCodec.BufferInfo()
            for (b in 0 until buckets) {
                val target = durationUs * b / buckets + durationUs / (buckets * 2)
                extractor.seekTo(target, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                codec.flush()
                var sumSq = 0.0
                var count = 0L
                var outputs = 0
                var guard = 0
                while (outputs < 3 && guard < 40) {
                    guard++
                    val inIdx = codec.dequeueInputBuffer(5000)
                    if (inIdx >= 0) {
                        val buf = codec.getInputBuffer(inIdx)!!
                        val n = extractor.readSampleData(buf, 0)
                        if (n < 0) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        } else {
                            codec.queueInputBuffer(inIdx, 0, n, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                    val outIdx = codec.dequeueOutputBuffer(info, 5000)
                    if (outIdx >= 0) {
                        val out = codec.getOutputBuffer(outIdx)
                        if (out != null && info.size > 0) {
                            out.position(info.offset)
                            out.limit(info.offset + info.size)
                            val shorts = out.order(ByteOrder.nativeOrder()).asShortBuffer()
                            val step = max(1, shorts.remaining() / 2048)
                            var i = 0
                            while (i < shorts.remaining()) {
                                val s = shorts.get(i).toDouble()
                                sumSq += s * s
                                count++
                                i += step
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        outputs++
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
                levels[b] = if (count > 0) sqrt(sumSq / count) else 0.0
            }

            val peak = levels.maxOrNull()?.takeIf { it > 0 } ?: return List(buckets) { 0 }
            return levels.map { v -> min(100, abs((v / peak * 100).toInt())) }
        } catch (e: Exception) {
            return null
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }

    /**
     * Loudness [perSecond] times a second over the whole song (0..100), for
     * the visualizer when live capture isn't allowed. Decodes sequentially,
     * reading every 4th sample to stay cheap.
     */
    private fun envelope(path: String, perSecond: Int): List<Int>? {
        if (envWanted != path) return null
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
                    extractor.selectTrack(i); format = f; break
                }
            }
            if (format == null) return null
            // Long mixes and audiobooks would take minutes to read in full.
            if (format.containsKey(MediaFormat.KEY_DURATION) &&
                format.getLong(MediaFormat.KEY_DURATION) > 20L * 60 * 1_000_000) return null
            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()

            val levels = ArrayList<Double>()
            var window = max(1, rate * channels / perSecond)
            var sumSq = 0.0
            var taken = 0L
            var seen = 0
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var idle = 0
            var floats = false
            var loops = 0
            while (true) {
                if (++loops % 64 == 0 && envWanted != path) return null
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(5000)
                    if (inIdx >= 0) {
                        val buf = codec.getInputBuffer(inIdx)!!
                        val n = extractor.readSampleData(buf, 0)
                        if (n < 0) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(inIdx, 0, n, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 5000)
                // A decoder that stops producing: give up after ~2 s idle.
                if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (++idle > 400) break
                    continue
                }
                idle = 0
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    floats = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    window = max(1, rate * channels / perSecond)
                } else if (outIdx >= 0) {
                    val out = codec.getOutputBuffer(outIdx)
                    if (out != null && info.size > 0) {
                        out.position(info.offset)
                        out.limit(info.offset + info.size)
                        val ordered = out.order(ByteOrder.nativeOrder())
                        val floatBuf = if (floats) ordered.asFloatBuffer() else null
                        val shortBuf = if (floats) null else ordered.asShortBuffer()
                        val count = floatBuf?.remaining() ?: shortBuf!!.remaining()
                        var i = 0
                        while (i < count) {
                            // Every 3rd value: an odd step reads both stereo channels.
                            if (i % 3 == 0) {
                                val s = if (floatBuf != null) floatBuf.get(i) * 32768.0
                                    else shortBuf!!.get(i).toDouble()
                                sumSq += s * s
                                taken++
                            }
                            seen++
                            if (seen >= window) {
                                levels.add(if (taken > 0) sqrt(sumSq / taken) else 0.0)
                                sumSq = 0.0; taken = 0; seen = 0
                            }
                            i++
                        }
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            val peak = levels.maxOrNull()?.takeIf { it > 0 } ?: return levels.map { 0 }
            return levels.map { v -> min(100, (v / peak * 100).toInt()) }
        } catch (e: Exception) {
            return null
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }
}

