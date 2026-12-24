// SPDX-License-Identifier: GPL-3.0-only
package io.syncwave.syncwave

// Compile only this file and production OutputGroup.kt on the JVM. The stubs
// check routing and scheduling at the JNI boundary, without an Android device.
internal class Decoder {
    val rate = 44100
    val channels = 2
    val durationUs = 2_000_000L
    val requests = mutableListOf<Long>()
    val marker = FloatArray(0)

    fun read(first: Long, buffer: FloatArray): Int {
        check(buffer === marker)
        requests.add(first)
        return 4096 // Metadata only. No sample content is read or written.
    }
}

private data class Action(val id: Int, val at: Long, val position: Long, val play: Boolean)
private data class Page(val id: Int, val first: Long, val marker: FloatArray, val count: Int)

internal object NativeAudio {
    val live = mutableMapOf<Long, Int>()
    val opened = mutableListOf<Int>()
    val closed = mutableListOf<Int>()
    val sleeping = mutableSetOf<Int>()
    val routes = mutableMapOf<Int, IntArray>()
    val needs = mutableMapOf<Int, Long>()
    val states = mutableMapOf<Int, LongArray>()
    val mixes = mutableMapOf<Int, OutputMix>()
    private val actions = mutableListOf<Action>()
    private val pages = mutableListOf<Page>()
    var cannotOpen: Int? = null
    var cannotWake: Int? = null
    var pinned: Int? = null

    fun reset() {
        check(live.isEmpty()) { "Leaked handles: $live" }
        check(opened.sorted() == closed.sorted()) { "Not every opened stream was closed exactly once" }
        opened.clear()
        closed.clear()
        sleeping.clear()
        routes.clear()
        needs.clear()
        states.clear()
        mixes.clear()
        actions.clear()
        pages.clear()
        cannotOpen = null
        cannotWake = null
        pinned = null
    }

    fun create(rate: Int, channels: Int, frames: Long, deviceId: Int): Long {
        check(channels == 2)
        check((rate == 44100 && frames == 88200L) || (rate == 48000 && frames == 48000L))
        if (cannotOpen == deviceId) return 0
        opened.add(deviceId)
        val handle = 1000L + opened.size
        live[handle] = deviceId
        return handle
    }

    fun routed(handle: Long): IntArray {
        val id = live.getValue(handle)
        return if (id in sleeping) intArrayOf() else routes[id] ?: intArrayOf(id)
    }

    fun demand(handle: Long) = needs[live.getValue(handle)] ?: -1L
    fun status(handle: Long) = states.getValue(live.getValue(handle)).copyOf()

    fun schedule(handle: Long, at: Long, position: Long, play: Boolean): Boolean {
        val id = live.getValue(handle)
        if (id in sleeping && id == cannotWake) return false
        sleeping.remove(id)
        actions.add(Action(id, at, position, play))
        return true
    }

    fun supply(handle: Long, first: Long, marker: FloatArray, count: Int): Boolean {
        val id = live.getValue(handle)
        pages.add(Page(id, first, marker, count))
        return id != pinned
    }

    fun mix(handle: Long, gain: Float, channel: Int, bass: Float, mid: Float,
            treble: Float, rate: Float, fade: Int) {
        mixes[live.getValue(handle)] = OutputMix(gain, channel, bass, mid, treble, rate, fade)
    }

    fun idle(handle: Long) { sleeping.add(live.getValue(handle)) }
    fun close(handle: Long) { closed.add(checkNotNull(live.remove(handle))) }

    fun expectSchedule(ids: List<Int>, at: Long, position: Long, modes: List<Boolean>) {
        val expected = modes.flatMap { mode -> ids.map { Action(it, at, position, mode) } }
        check(actions == expected) { "Expected $expected but got $actions" }
        actions.clear()
    }

    fun expectSilent() = check(actions.none { it.play })
    fun expectPages(ids: List<Int>, first: Long, marker: FloatArray) {
        check(pages == ids.map { Page(it, first, marker, 4096) })
        pages.clear()
    }
}

private fun expectFailure(message: String, block: () -> Unit) {
    val error = runCatching(block).exceptionOrNull()
    check(error is IllegalStateException && error.message == message) {
        "Expected routing error '$message', got $error"
    }
}

fun main() {
    var passed = 0
    fun test(name: String, run: NativeAudio.() -> Unit) {
        NativeAudio.run()
        NativeAudio.reset()
        println("PASS $name")
        passed++
    }

    val pair = listOf(11, 22)
    test("system output keeps Android-managed mirrors on one renderer") {
        routes[0] = intArrayOf(0, 11, 22, 22)
        OutputGroup.open(emptyList(), null).use {
            check(opened == listOf(0))
            check(it.routed() == pair.toSet())
            it.schedule(75L, 0L, true)
            expectSchedule(listOf(0), 75L, 0L, listOf(true))
        }
    }

    test("one decode serves the earliest demand across four renderers") {
        val file = Decoder()
        val ids = listOf(11, 22, 33, 44)
        OutputGroup.open(ids, file).use {
            check(it.routed() == ids.toSet())
            check(!it.fill(file, file.marker))
            check(file.requests.isEmpty())
            needs[11] = 8192
            needs[22] = 4096
            needs[33] = 4096
            check(it.fill(file, file.marker))
            check(file.requests == listOf(4096L))
            expectPages(ids, 4096, file.marker)
            pinned = 11
            check(!it.fill(file, file.marker))
            expectPages(ids, 4096, file.marker)
        }
    }

    test("mix, start, seek and pause retain the same clock and position") {
        OutputGroup.open(pair, Decoder()).use {
            val settings = OutputMix(.6f, 1, 0f, 1f, 2f, 1.001f, 35)
            it.mix(settings)
            check(mixes == pair.associateWith { settings })
            it.schedule(1200000, 0, true)
            expectSchedule(pair, 1200000, 0, listOf(true))
            it.schedule(1300000, 700000, true)
            expectSchedule(pair, 1300000, 700000, listOf(true))
            it.schedule(1500000, 900000, false)
            expectSchedule(pair, 1500000, 900000, listOf(false))
        }
    }

    test("aggregate status uses minimum buffer, maximum latency and all-ended") {
        states[11] = longArrayOf(100, 0, 20, 500, 2, 1, 11)
        states[22] = longArrayOf(96, 1, 45, 450, 3, 0, 22)
        OutputGroup.open(pair, Decoder()).use {
            check(it.status().contentEquals(longArrayOf(100, 1, 45, 450, 5, 0, 11)))
            states[22] = longArrayOf(100, 0, 45, 450, 3, 1, 22)
            check(it.status()[5] == 1L)
        }
    }

    test("idle reopens every speaker silently before playback") {
        val group = OutputGroup.open(pair, Decoder())
        group.use {
            it.idle()
            check(sleeping == pair.toSet() && it.routed().isEmpty())
            it.schedule(5000, 50, true)
            expectSchedule(pair, 5000, 50, listOf(false, true))
            check(it.routed() == pair.toSet())
        }
        group.close() // Cleanup is idempotent.
    }

    test("a failed second open releases the first without a system fallback") {
        cannotOpen = 22
        expectFailure(OutputGroup.UNSUPPORTED) { OutputGroup.open(pair, null) }
        check(opened == listOf(11) && closed == opened)
    }

    for (actual in listOf(intArrayOf(11), intArrayOf(33), intArrayOf(11, 22), intArrayOf())) {
        test("reject unexpected second route ${actual.contentToString()} before playback") {
            routes[22] = actual
            expectFailure(OutputGroup.UNSUPPORTED) { OutputGroup.open(pair, null) }
            check(opened == pair)
            expectSilent()
        }
    }

    test("route changed after setup prevents any play request") {
        OutputGroup.open(pair, null).use { group ->
            routes[11] = intArrayOf(22)
            expectFailure(OutputGroup.LOST) { group.schedule(100, 0, true) }
            expectSilent()
        }
    }

    test("failed idle reopen never starts a partial group") {
        OutputGroup.open(pair, null).use { group ->
            group.idle()
            cannotWake = 22
            expectFailure(OutputGroup.LOST) { group.schedule(100, 0, true) }
            expectSilent()
        }
    }

    test("failed demand on any renderer blocks the whole decode") {
        val file = Decoder()
        needs[11] = 4096
        needs[22] = -2
        OutputGroup.open(pair, file).use { group ->
            expectFailure(OutputGroup.LOST) { group.fill(file, file.marker) }
            check(file.requests.isEmpty())
        }
    }

    println("$passed output-group tests passed")
}
