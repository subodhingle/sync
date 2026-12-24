package io.syncwave.syncwave

import java.io.Closeable

/** A single decoder drives one native renderer per selected media output.
 * All methods run on the decode worker. Each renderer has its own DAC clock.
 * A route ID of zero delegates routing to Android, including system sharing.
 */
internal class OutputGroup private constructor(
    private val ids: List<Int>,
    private val handles: LongArray
) : Closeable {
    private var idle = false

    companion object {
        const val LOST = "Bluetooth routing changed. Playback paused. Reconnect the speakers or use system output."
        const val UNSUPPORTED = "Android could not route audio separately to these speakers. Try system audio sharing or connect each speaker to a different phone."

        fun open(ids: List<Int>, file: Decoder?): OutputGroup {
            val handles = LongArray(maxOf(1, ids.size))
            val group = OutputGroup(ids, handles)
            val rate = file?.rate ?: 48000
            val width = file?.channels ?: 2
            val frames = if (file == null) 48000L else file.durationUs * rate / 1000000L
            try {
                for (i in handles.indices) {
                    handles[i] = NativeAudio.create(rate, width, frames, ids.getOrNull(i) ?: 0)
                    check(handles[i] != 0L) {
                        if (ids.isEmpty()) "Audio output unavailable" else UNSUPPORTED
                    }
                }
                // The final open can redirect an earlier stream. All renderers
                // are silent until we've verified the complete set together.
                if (ids.isNotEmpty()) {
                    Thread.sleep(120)
                    group.verify(UNSUPPORTED)
                }
                return group
            } catch (e: Throwable) {
                group.close()
                throw e
            }
        }
    }

    fun routed(): Set<Int> {
        if (idle) return emptySet()
        val result = mutableSetOf<Int>()
        for (handle in handles) {
            for (id in NativeAudio.routed(handle)) if (id > 0) result.add(id)
        }
        return result
    }

    private fun verify(message: String) {
        if (ids.isEmpty()) return
        for (i in handles.indices) {
            check(NativeAudio.routed(handles[i]).singleOrNull() == ids[i]) { message }
        }
    }

    fun schedule(at: Long, position: Long, playing: Boolean) {
        val message = if (ids.isEmpty()) "Cannot restart audio output" else LOST
        if (ids.isNotEmpty()) {
            if (idle) {
                // Reopen the complete group without making a single stream
                // audible until the other endpoints are also available.
                for (handle in handles) check(NativeAudio.schedule(handle, at, position, false)) { LOST }
                Thread.sleep(120)
            }
            verify(LOST)
        }
        for (handle in handles) {
            check(NativeAudio.schedule(handle, at, position, playing)) { message }
        }
        idle = false
    }

    fun mix(settings: OutputMix) {
        for (handle in handles) with(settings) {
            NativeAudio.mix(handle, gain, channel, bass, mid, treble, rate, fade)
        }
    }

    fun fill(file: Decoder, buffer: FloatArray): Boolean {
        var first = Long.MAX_VALUE
        for (handle in handles) {
            val needed = NativeAudio.demand(handle)
            check(needed != -2L) {
                if (ids.isEmpty()) "Audio output disconnected" else LOST
            }
            if (needed >= 0) first = minOf(first, needed)
        }
        if (first == Long.MAX_VALUE) return false
        val size = file.read(first, buffer)
        // Rings accept a repeated page idempotently. A pinned slot is retried
        // on the next pump, without starving the other outputs.
        var allAccepted = true
        for (handle in handles) {
            if (!NativeAudio.supply(handle, first, buffer, size)) allAccepted = false
        }
        return allAccepted
    }

    fun status(): LongArray {
        val state = NativeAudio.status(handles[0])
        for (i in 1 until handles.size) {
            val other = NativeAudio.status(handles[i])
            // Keep a stable primary position. Readiness uses the least buffered
            // stream, and a track ends only after every speaker has finished.
            state[1] = maxOf(state[1], other[1])
            state[2] = maxOf(state[2], other[2])
            state[3] = minOf(state[3], other[3])
            state[4] += other[4]
            state[5] = minOf(state[5], other[5])
        }
        return state
    }

    fun idle() {
        for (handle in handles) NativeAudio.idle(handle)
        idle = true
    }

    override fun close() {
        for (i in handles.indices) {
            if (handles[i] != 0L) NativeAudio.close(handles[i])
            handles[i] = 0L
        }
    }
}

internal data class OutputMix(
    val gain: Float, val channel: Int, val bass: Float, val mid: Float,
    val treble: Float, val rate: Float, val fade: Int
)
