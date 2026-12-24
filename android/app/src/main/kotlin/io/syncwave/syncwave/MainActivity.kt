package io.syncwave.syncwave

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.*
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private val workerThread = HandlerThread("SyncWave decode")
    private lateinit var worker: Handler
    private lateinit var bridge: MethodChannel
    private lateinit var scanner: MethodChannel
    private lateinit var outputs: MethodChannel
    private var pendingScan: MethodChannel.Result? = null
    private val manager by lazy { getSystemService(AUDIO_SERVICE) as AudioManager }
    @Volatile private var alive = false
    private var decoder: Decoder? = null
    private var group: OutputGroup? = null
    private var selected = emptyList<Int>()
    private var mix: OutputMix? = null
    private var playRequested = false
    private var pauseAtUs = 0L
    private var stoppedPosition = 0L
    private var routeError: String? = null
    private var buffer = FloatArray(0)
    private var failure: String? = null
    private var lastRoute: String? = null
    private var focusHeld = false
    private var publication = 0
    private val channels = listOf("full","left","right","center","rearLeft","rearRight","sub")
    private val focus by lazy {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener({ change ->
                if (change < 0) { focusHeld = false; interruptPlayback() }
            }, main).build()
    }
    private val noisy = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) { interruptPlayback() }
    }
    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) {
            if (alive && selected.any { id -> removed.any { it.id == id } }) {
                routeLost(OutputGroup.LOST)
            }
        }
    }

    private fun now() = System.nanoTime()/1000L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        workerThread.start()
        worker = Handler(workerThread.looper)
        alive = true
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"syncwave/audio")
        bridge.setMethodCallHandler(::receive)
        outputs = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncwave/outputs")
        outputs.setMethodCallHandler(::receiveOutputs)
        manager.registerAudioDeviceCallback(deviceCallback, worker)
        scanner = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncwave/qr")
        scanner.setMethodCallHandler { call, result ->
            when {
                call.method != "scan" -> result.notImplemented()
                pendingScan != null -> result.error("busy", "Scan already running", null)
                else -> {
                    pendingScan = result
                    try {
                        // FlutterActivity extends Activity, not AndroidX ComponentActivity.
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent(this, PartyCodeActivity::class.java), PartyCodeActivity.REQUEST)
                    } catch (_: Exception) {
                        pendingScan = null
                        result.error("camera", "Camera unavailable", null)
                    }
                }
            }
        }
        MediaService.dispatch = { command -> if (alive) bridge.invokeMethod("control",command) }
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(noisy,filter,RECEIVER_NOT_EXPORTED)
        else registerReceiver(noisy,filter)
    }

    @Deprecated("FlutterActivity forwards plugin results through the platform Activity API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PartyCodeActivity.REQUEST || pendingScan == null) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingScan
        pendingScan = null
        when (resultCode) {
            RESULT_OK -> result?.success(data?.getStringExtra(PartyCodeActivity.CODE))
            RESULT_CANCELED -> result?.success(null)
            else -> result?.error("camera", "Camera unavailable", null)
        }
    }

    private fun receiveOutputs(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pair", "pick" -> {
                val picker = call.method == "pick" && Build.VERSION.SDK_INT >= 34 &&
                    runCatching { MediaRouter2.getInstance(this).showSystemOutputSwitcher() }.getOrDefault(false)
                val shown = picker || runCatching {
                    startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    true
                }.getOrDefault(false)
                result.success(shown)
            }
            "list", "configure" -> worker.post {
                try {
                    if (call.method == "configure") {
                        val ids = requireNotNull(call.argument<List<String>>("ids"))
                        configureOutputs(ids.map { it.toInt() })
                    }
                    val snapshot = listOutputs()
                    main.post { result.success(snapshot) }
                } catch (error: Exception) {
                    main.post { result.error("outputs", error.message, null) }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun bluetoothOutputs() = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        .filter { it.isSink && it.id > 0 && when (it.type) {
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER -> true
            else -> false
        } }.distinctBy { it.id }

    private fun listOutputs(): Map<String, Any?> {
        val active = group?.routed().orEmpty()
        val outputs = bluetoothOutputs().map { device ->
            mapOf(
                "id" to device.id.toString(),
                "name" to device.productName.toString().ifBlank { "Bluetooth speaker" },
                "kind" to "bluetooth",
                "active" to (device.id in active),
                "selectable" to true
            )
        }
        return mapOf("outputs" to outputs, "direct" to true, "systemPicker" to true,
            "selected" to selected.map { it.toString() }, "message" to routeError)
    }

    private fun requireConnected(ids: List<Int>) {
        if (ids.isEmpty()) return
        require(ids.size in 2..4 && ids.toSet().size == ids.size) {
            "Choose two to four different Bluetooth speakers."
        }
        val available = bluetoothOutputs().map { it.id }
        check(available.containsAll(ids)) { "Reconnect each Bluetooth speaker and refresh the list." }
    }

    private fun configureOutputs(ids: List<Int>) {
        val current = group?.status()
        check((!playRequested || current?.get(5) == 1L) &&
            current?.get(1) != 1L && now() >= pauseAtUs) {
            "Pause playback before changing speakers."
        }
        requireConnected(ids)
        val file = decoder
        val position = current?.get(0) ?: stoppedPosition
        // Keep the old group until the new routes pass a silent check. If a
        // song is paused, also prime its replacement at the same position.
        if (file == null) {
            if (ids.isNotEmpty()) OutputGroup.open(ids, null).use { requireConnected(ids) }
        } else {
            val candidate = OutputGroup.open(ids, file)
            try {
                mix?.let { candidate.mix(it) }
                candidate.schedule(now(), position, false)
                for (page in 0 until 8) if (!candidate.fill(file, buffer)) break
                requireConnected(ids)
            } catch (error: Throwable) {
                candidate.close()
                throw error
            }
            group?.close()
            group = candidate
            worker.removeCallbacks(pump)
            worker.post(pump)
            idleAfter(now())
        }
        selected = ids
        playRequested = false
        routeError = null
        failure = null
        main.post { if (alive) bridge.invokeMethod("control", "route") }
    }

    private fun routeLost(reason: String) {
        val current = group
        if (current != null) stoppedPosition = current.status()[0]
        worker.removeCallbacks(pump)
        worker.removeCallbacks(idle)
        current?.close()
        group = null
        routeError = reason
        failure = reason
        playRequested = false
        pauseAtUs = 0L
        publishAt(now(), stoppedPosition, false)
        if (current != null) main.post { if (alive) bridge.invokeMethod("control", "pause") }
    }

    private fun interruptPlayback() {
        if (!alive) return
        worker.post {
            val current = group ?: return@post
            val position = current.status()[0]
            try {
                current.schedule(now(), position, false)
                playRequested = false
                pauseAtUs = now()
                publishAt(now(), position, false)
                idleAfter(now())
            } catch (error: Exception) {
                routeLost(error.message ?: OutputGroup.LOST)
            }
        }
        bridge.invokeMethod("control","pause")
    }

    private fun publishAt(at: Long, position: Long, playing: Boolean) {
        main.post {
            val version = ++publication
            main.postDelayed({
                if (alive && version == publication) {
                    MediaService.positionMs = position / 1000
                    MediaService.playing = playing
                    MediaService.active?.publish()
                    if (!playing && focusHeld) {
                        manager.abandonAudioFocusRequest(focus)
                        focusHeld = false
                    }
                }
            }, ((at - now())/1000).coerceAtLeast(0))
        }
    }

    private fun receive(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "now") { result.success(now()); return }
        if (call.method == "androidVersion") { result.success(Build.VERSION.SDK_INT); return }
        if (call.method == "schedule" && call.argument<Boolean>("playing") == true) {
            try {
                if (!focusHeld) focusHeld = manager.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                check(focusHeld) { "Audio focus is unavailable" }
                MediaService.playing = true
                startForegroundService(Intent(this,MediaService::class.java))
            } catch (error: Exception) {
                if (focusHeld) manager.abandonAudioFocusRequest(focus)
                focusHeld = false
                result.error("focus",error.message,null)
                return
            }
        }
        worker.post {
            try {
                fun number(name: String, fallback: Number = 0) = call.argument<Number>(name) ?: fallback
                val data: Any? = when (call.method) {
                    "prepare" -> prepare(requireNotNull(call.argument<String>("path")),
                        call.argument<String>("title"),call.argument<String>("artist"))
                    "reference" -> Decoder(requireNotNull(call.argument<String>("path"))).use { it.reference() }
                    "status" -> status()
                    "schedule" -> {
                        val at = number("atUs").toLong()
                        val position = number("positionUs").toLong()
                        val play = call.argument<Boolean>("playing") == true
                        val current = group
                        if (current == null && !play && routeError != null) {
                            // Flutter acknowledges a route-loss pause through
                            // this same channel. Keep the decoder recoverable.
                            stoppedPosition = position
                            main.post { result.success(null) }
                            return@post
                        }
                        checkNotNull(current) { failure ?: "Select audio first" }
                        if (play) requireConnected(selected)
                        current.schedule(at, position, play)
                        playRequested = play
                        pauseAtUs = if (play) 0L else at
                        worker.removeCallbacks(idle)
                        if (!play) idleAfter(at)
                        publishAt(at,position,play)
                        worker.removeCallbacks(pump)
                        worker.post(pump)
                        null
                    }
                    "mix" -> {
                        val settings = OutputMix(number("gain",1).toFloat(),
                            channels.indexOf(call.argument<String>("channel")),number("bass").toFloat(),
                            number("mid").toFloat(),number("treble").toFloat(),number("rate",1).toFloat(),
                            number("fadeMs",5).toInt())
                        mix = settings
                        group?.mix(settings)
                        null
                    }
                    "dispose" -> { releaseAudio(); null }
                    else -> { main.post { result.notImplemented() }; return@post }
                }
                main.post { result.success(data) }
            } catch (error: Throwable) {
                if (call.method == "schedule" && selected.isNotEmpty()) {
                    routeLost(error.message ?: OutputGroup.LOST)
                } else if (call.method == "prepare" || call.method == "schedule") {
                    releaseAudio()
                }
                main.post { result.error("audio",error.message,null) }
            }
        }
    }

    private fun prepare(path: String, title: String?, artist: String?): Map<String,Any> {
        releaseAudio()
        failure = null
        requireConnected(selected)
        val file = Decoder(path)
        decoder = file
        val metadata = file.metadata(title,artist)
        buffer = FloatArray(file.channels*4096)
        val current = OutputGroup.open(selected, file)
        group = current
        for (page in 0 until 4) if (!current.fill(file, buffer)) break
        check(current.status()[3] > 0) { "Empty audio file" }
        routeError = null
        main.post {
            MediaService.title = metadata["title"].toString()
            MediaService.artist = metadata["artist"]?.toString() ?: ""
            MediaService.durationMs = file.durationUs/1000
        }
        worker.post(pump)
        idleAfter(now())
        return metadata
    }

    private val idle = Runnable {
        group?.idle()
        worker.removeCallbacks(pump)
    }

    private fun idleAfter(at: Long) {
        worker.removeCallbacks(idle)
        worker.postDelayed(idle, 3000L + ((at-now())/1000).coerceAtLeast(0L))
    }

    private val pump = object : Runnable {
        override fun run() {
            if (!alive) return
            val current = group ?: return
            val file = decoder ?: return
            try {
                worker.postDelayed(this, if (current.fill(file, buffer)) 0L else 30L)
            } catch (error: Throwable) {
                if (selected.isNotEmpty() && error.message == OutputGroup.LOST) {
                    routeLost(OutputGroup.LOST)
                    return
                }
                failure = error.message ?: "Decoder stopped"
                releaseAudio()
                main.post { if (alive) bridge.invokeMethod("control","pause") }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun route(deviceId: Int): String {
        val devices = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val device = devices.firstOrNull { it.id == deviceId }
            ?: devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP && manager.isBluetoothA2dpOn }
            ?: devices.firstOrNull { it.type in listOf(AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_USB_HEADSET) }
            ?: return "System output"
        val kind = when (device.type) {
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> return "Phone speaker"
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_BLE_SPEAKER, AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth"
            AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "Headphones"
            AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> "USB"
            else -> "Audio"
        }
        return kind + " · " + device.productName
    }

    private fun status(): Map<String,Any> {
        failure?.let { error(it) }
        val s = group?.status() ?: LongArray(7)
        val route = if (selected.isNotEmpty()) {
            "Bluetooth · ${selected.size} speakers"
        } else try { route(s[6].toInt()) } catch (_: SecurityException) { "System output" }
        if (lastRoute != null && route != lastRoute) main.post {
            if (alive) bridge.invokeMethod("control","route")
        }
        lastRoute = route
        return mapOf("positionUs" to s[0], "playing" to (s[1] == 1L), "latencyUs" to s[2],
            "bufferUs" to s[3], "underruns" to s[4], "ended" to (s[5] == 1L), "route" to route)
    }

    private fun releaseAudio() {
        worker.removeCallbacks(pump)
        worker.removeCallbacks(idle)
        group?.close()
        group = null
        playRequested = false
        pauseAtUs = 0L
        stoppedPosition = 0L
        mix = null
        decoder?.close()
        decoder = null
        main.post {
            publication++
            if (focusHeld) manager.abandonAudioFocusRequest(focus)
            focusHeld = false
            stopService(Intent(this,MediaService::class.java))
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        alive = false
        unregisterReceiver(noisy)
        manager.unregisterAudioDeviceCallback(deviceCallback)
        MediaService.dispatch = null
        bridge.setMethodCallHandler(null)
        outputs.setMethodCallHandler(null)
        scanner.setMethodCallHandler(null)
        pendingScan?.success(null)
        pendingScan = null
        worker.post { releaseAudio(); workerThread.quitSafely() }
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
