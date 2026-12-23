package io.syncwave.syncwave

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import java.io.Closeable
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.roundToInt

/** A single-reader, random-access source. Never invoked on the audio thread. */
internal class Decoder(private val path: String) : Closeable {
    private val source = MediaExtractor()
    private var codec: MediaCodec? = null
    private val info = MediaCodec.BufferInfo()
    private var packet = ByteBuffer.allocate(0)
    private var raw = ByteBuffer.allocateDirect(0)
    private var encoding = AudioFormat.ENCODING_PCM_16BIT
    private var inputEnded = false
    private var outputEnded = false
    private var packetFrame = 0L
    private var next = 0L
    private var firstPts = 0L
    var rate = 0
        private set
    var channels = 0
        private set
    var durationUs = 0L
        private set

    init {
        try {
            source.setDataSource(path)
            val track = (0 until source.trackCount).firstOrNull {
                source.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: error("No supported audio track found")
            source.selectTrack(track)
            val format = source.getTrackFormat(track)
            val mime = requireNotNull(format.getString(MediaFormat.KEY_MIME))
            formatChanged(format)
            if (format.containsKey(MediaFormat.KEY_DURATION)) durationUs = format.getLong(MediaFormat.KEY_DURATION)
            if (durationUs <= 0) {
                val reader = MediaMetadataRetriever()
                try {
                    reader.setDataSource(path)
                    durationUs = (reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0) * 1000
                } finally { reader.release() }
            }
            require(durationUs > 0 && durationUs <= 24L * 3600 * 1000000) { "Invalid audio duration" }
            if (mime == MediaFormat.MIMETYPE_AUDIO_RAW) {
                raw = ByteBuffer.allocateDirect(1024 * 1024).order(ByteOrder.LITTLE_ENDIAN)
            } else {
                codec = MediaCodec.createDecoderByType(mime)
                codec!!.configure(format, null, null, 0)
                codec!!.start()
            }
            check(readPacket()) { "No decodable samples" }
            firstPts = packetFrame
        } catch (e: Throwable) {
            close()
            throw e
        }
    }

    private fun formatChanged(format: MediaFormat) {
        val hz = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val count = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        require(hz in 8000..384000 && count in 1..8) { "Unsupported sample rate or channel count" }
        require(next == 0L || channels == count && rate == hz) { "Format changed during playback" }
        rate = hz
        channels = count
        if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) encoding = format.getInteger(MediaFormat.KEY_PCM_ENCODING)
    }

    private fun readPacket(): Boolean {
        val decoder = codec
        val deadline = System.nanoTime() + 4_000_000_000L
        while (!outputEnded) {
            check(System.nanoTime() < deadline) { "Audio decoder timed out" }
            if (decoder == null) {
                raw.clear()
                val size = source.readSampleData(raw, 0)
                if (size <= 0) { outputEnded = true; return false }
                packetFrame = source.sampleTime * rate / 1000000
                raw.position(0)
                raw.limit(size)
                packet = raw
                source.advance()
                return true
            }
            if (!inputEnded) {
                val slot = decoder.dequeueInputBuffer(1500)
                if (slot >= 0) {
                    val buffer = requireNotNull(decoder.getInputBuffer(slot))
                    buffer.clear()
                    val size = source.readSampleData(buffer, 0)
                    if (size < 0) {
                        inputEnded = true
                        decoder.queueInputBuffer(slot, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    } else {
                        decoder.queueInputBuffer(slot, 0, size, source.sampleTime, 0)
                        source.advance()
                    }
                }
            }
            val id = decoder.dequeueOutputBuffer(info, 1500)
            if (id == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) formatChanged(decoder.outputFormat)
            if (id >= 0) {
                outputEnded = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                try {
                    if (info.size == 0 || info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) continue
                    val data = requireNotNull(decoder.getOutputBuffer(id))
                    data.position(info.offset)
                    data.limit(info.offset + info.size)
                    packetFrame = info.presentationTimeUs * rate / 1000000
                    if (packet.capacity() < info.size)
                        packet = ByteBuffer.allocate(info.size).order(ByteOrder.LITTLE_ENDIAN)
                    packet.clear()
                    packet.put(data)
                    packet.flip()
                    return true
                } finally { decoder.releaseOutputBuffer(id, false) }
            }
        }
        return false
    }

    private val bytesPerFrame: Int get() = channels * when (encoding) {
        AudioFormat.ENCODING_PCM_8BIT -> 1
        AudioFormat.ENCODING_PCM_24BIT_PACKED -> 3
        AudioFormat.ENCODING_PCM_FLOAT, AudioFormat.ENCODING_PCM_32BIT -> 4
        AudioFormat.ENCODING_PCM_16BIT -> 2
        else -> error("Unsupported PCM encoding")
    }

    fun read(frame: Long, samples: FloatArray): Int {
        if (frame != next) {
            // Start slightly early so inter-frame codecs can reconstruct history.
            source.seekTo((frame * 1000000 / rate - 150000).coerceAtLeast(0L), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            codec?.flush()
            inputEnded = false
            outputEnded = false
            packet.limit(0)
            if (!readPacket()) return 0
            var skipFrames = (frame - (packetFrame-firstPts)).coerceAtLeast(0L)
            while (skipFrames > 0) {
                val amount = minOf(skipFrames, (packet.remaining()/bytesPerFrame).toLong()).toInt()
                packet.position(packet.position() + amount*bytesPerFrame)
                skipFrames -= amount
                if (skipFrames > 0 && !readPacket()) return 0
            }
            next = frame
        }
        var index = 0
        while (index < samples.size) {
            if (packet.remaining() < bytesPerFrame && !readPacket()) break
            val count = minOf(packet.remaining() / bytesPerFrame * channels, samples.size-index)
            require(count > 0) { "Truncated audio packet" }
            repeat(count) {
                samples[index++] = when (encoding) {
                    AudioFormat.ENCODING_PCM_8BIT -> ((packet.get().toInt() and 255)-128)/128f
                    AudioFormat.ENCODING_PCM_24BIT_PACKED -> {
                        val low = packet.get().toInt() and 255
                        val mid = packet.get().toInt() and 255
                        val high = packet.get().toInt()
                        ((high shl 16) or (mid shl 8) or low)/8388608f
                    }
                    AudioFormat.ENCODING_PCM_32BIT -> packet.int/2147483648f
                    AudioFormat.ENCODING_PCM_FLOAT -> packet.float.let { if (it.isFinite()) it.coerceIn(-1f,1f) else 0f }
                    else -> packet.short/32768f
                }
            }
        }
        val frames = index / channels
        next += frames
        return frames
    }

    fun metadata(title: String?, artist: String?): Map<String, Any> {
        val values = mutableMapOf<String,Any>("durationUs" to durationUs,
            "channels" to channels, "title" to (title ?: File(path).nameWithoutExtension),
            "artist" to (artist ?: ""))
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(path)
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)?.let { values["title"] = it }
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)?.let { values["artist"] = it }
            reader.embeddedPicture?.takeIf { it.size <= 4 * 1024 * 1024 }?.let { values["art"] = it }
        } catch (_: RuntimeException) {
            // Malformed metadata should not prevent PCM playback.
        } finally { reader.release() }
        return values
    }

    /** Decode only user-chosen audio. The caller owns the resulting bytes. */
    fun reference(): ByteArray {
        val samples = FloatArray(2*rate*channels)
        val frames = read(0, samples)
        val out = ByteBuffer.allocate((frames*16000L/rate).toInt()*2).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until out.capacity()/2) {
            val first = (i*rate.toLong()/16000).toInt()
            val last = maxOf(first+1,((i+1)*rate.toLong()/16000).toInt())
            var sum = 0f
            for (j in first*channels until last*channels) sum += samples[j]
            out.putShort((sum.coerceIn(-1f*(last-first)*channels, 1f*(last-first)*channels)
                /((last-first)*channels)*32767).roundToInt().toShort())
        }
        return out.array()
    }

    override fun close() {
        codec?.release()
        source.release()
    }
}
