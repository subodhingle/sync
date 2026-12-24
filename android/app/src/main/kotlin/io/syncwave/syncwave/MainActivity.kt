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
    private var pendingScan: MethodChannel.Result? = null
    private val manager by lazy { getSystemService(AUDIO_SERVICE) as AudioManager }
    @Volatile private var alive = false
    private var decoder: Decoder? = null
    private var handle = 0L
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

    private fun now() = System.nanoTime()/1000L

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        workerThread.start()
        worker = Handler(workerThread.looper)
        alive = true
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"syncwave/audio")
        bridge.setMethodCallHandler(::receive)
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

    private fun interruptPlayback() {
        if (!alive) return
        worker.post {
            if (handle != 0L) {
                val position = NativeAudio.status(handle)[0]
                NativeAudio.schedule(handle,now(),position,false)
                publishAt(now(),position,false)
                idleAfter(now())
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
                        check(handle != 0L) { failure ?: "Select audio first" }
                        val at = number("atUs").toLong()
                        val position = number("positionUs").toLong()
                        val play = call.argument<Boolean>("playing") == true
                        check(NativeAudio.schedule(handle,at,position,play)) { "Cannot restart audio output" }
                        worker.removeCallbacks(idle)
                        if (!play) idleAfter(at)
                        publishAt(at,position,play)
                        worker.removeCallbacks(pump)
                        worker.post(pump)
                        null
                    }
                    "mix" -> {
                        if (handle != 0L) NativeAudio.mix(handle,number("gain",1).toFloat(),
                            channels.indexOf(call.argument<String>("channel")),number("bass").toFloat(),
                            number("mid").toFloat(),number("treble").toFloat(),number("rate",1).toFloat(),
                            number("fadeMs",5).toInt())
                        null
                    }
                    "dispose" -> { releaseAudio(); null }
                    else -> { main.post { result.notImplemented() }; return@post }
                }
                main.post { result.success(data) }
            } catch (error: Throwable) {
                if (call.method == "prepare" || call.method == "schedule") releaseAudio()
                main.post { result.error("audio",error.message,null) }
            }
        }
    }

    private fun prepare(path: String, title: String?, artist: String?): Map<String,Any> {
        releaseAudio()
        failure = null
        val file = Decoder(path)
        decoder = file
        val metadata = file.metadata(title,artist)
        buffer = FloatArray(file.channels*4096)
        handle = NativeAudio.create(file.rate,file.channels,file.durationUs*file.rate/1000000)
        check(handle != 0L) { "Audio output unavailable" }
        for (page in 0 until 4) if (!fill()) break
        check(NativeAudio.status(handle)[3] > 0) { "Empty audio file" }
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
        if (handle != 0L) {
            NativeAudio.idle(handle)
            worker.removeCallbacks(pump)
        }
    }

    private fun idleAfter(at: Long) {
        worker.removeCallbacks(idle)
        worker.postDelayed(idle, 3000L + ((at-now())/1000).coerceAtLeast(0L))
    }

    private fun fill(): Boolean {
        val frame = NativeAudio.demand(handle)
        if (frame < 0) return false
        val size = requireNotNull(decoder).read(frame,buffer)
        return NativeAudio.supply(handle,frame,buffer,size)
    }

    private val pump = object : Runnable {
        override fun run() {
            if (!alive || handle == 0L) return
            try {
                worker.postDelayed(this, if (fill()) 0L else 30L)
            } catch (error: Throwable) {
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
        val s = if (handle == 0L) LongArray(7) else NativeAudio.status(handle)
        val route = try { route(s[6].toInt()) } catch (_: SecurityException) { "System output" }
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
        if (handle != 0L) NativeAudio.close(handle)
        handle = 0L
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
        MediaService.dispatch = null
        bridge.setMethodCallHandler(null)
        scanner.setMethodCallHandler(null)
        pendingScan?.success(null)
        pendingScan = null
        worker.post { releaseAudio(); workerThread.quitSafely() }
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
