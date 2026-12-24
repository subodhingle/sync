package io.syncwave.syncwave

internal object NativeAudio {
    init { System.loadLibrary("syncwave_audio") }
    external fun create(rate: Int, channels: Int, frames: Long, deviceId: Int = 0): Long
    external fun routed(handle: Long): IntArray
    external fun close(handle: Long)
    external fun demand(handle: Long): Long
    external fun supply(handle: Long, frame: Long, buffer: FloatArray, count: Int): Boolean
    external fun idle(handle: Long)
    external fun schedule(handle: Long, atUs: Long, positionUs: Long, playing: Boolean): Boolean
    external fun status(handle: Long): LongArray
    external fun mix(handle: Long, gain: Float, channel: Int, bass: Float, mid: Float,
                     treble: Float, rate: Float, fade: Int)
}
