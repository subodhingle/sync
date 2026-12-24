package io.syncwave.syncwave

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.FrameLayout
import android.widget.TextView
import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import kotlin.math.abs

/** A private, one-shot camera. No frames are saved or sent through Flutter. */
class PartyCodeActivity : Activity(), SurfaceHolder.Callback {
    companion object {
        const val REQUEST = 0x5357
        const val CODE = "invite"
    }

    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("SyncWave QR")
    private lateinit var worker: Handler
    private lateinit var manager: CameraManager
    private lateinit var cameraId: String
    private lateinit var size: Size
    private lateinit var preview: SurfaceView
    private var continuousFocus = false
    private var resumed = false
    private var ready = false
    private var device: CameraDevice? = null
    private var reader: ImageReader? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        thread.start()
        worker = Handler(thread.looper)
        try {
            manager = requireNotNull(getSystemService(CameraManager::class.java))
            val cameras = manager.cameraIdList
            cameraId = cameras.firstOrNull {
                manager.getCameraCharacteristics(it)[CameraCharacteristics.LENS_FACING] ==
                    CameraCharacteristics.LENS_FACING_BACK
            } ?: cameras.first()
            val info = manager.getCameraCharacteristics(cameraId)
            val map = requireNotNull(info[CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP])
            val previews = map.getOutputSizes(SurfaceHolder::class.java).toSet()
            size = map.getOutputSizes(ImageFormat.YUV_420_888)
                .filter { it in previews && it.width * it.height <= 1920 * 1080 }
                .minBy { abs(it.width * it.height - 1280 * 720) }
            continuousFocus = info[CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES]
                ?.contains(CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE) == true
            showPreview(info[CameraCharacteristics.SENSOR_ORIENTATION] ?: 90)
        } catch (_: Exception) {
            unavailable()
        }
    }

    private fun showPreview(sensorRotation: Int) {
        val root = FrameLayout(this)
        root.setBackgroundColor(Color.BLACK)
        root.fitsSystemWindows = true
        preview = object : SurfaceView(this) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val width = MeasureSpec.getSize(widthMeasureSpec)
                val height = MeasureSpec.getSize(heightMeasureSpec)
                val swap = (sensorRotation / 90 + (display?.rotation ?: 0)) % 2 != 0
                val w = if (swap) size.height else size.width
                val h = if (swap) size.width else size.height
                val scale = minOf(width.toFloat() / w, height.toFloat() / h)
                setMeasuredDimension((scale * w).toInt(), (scale * h).toInt())
            }
        }
        preview.holder.setFixedSize(size.width, size.height)
        preview.holder.addCallback(this)
        root.addView(preview, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT, Gravity.CENTER))
        val margin = (16 * resources.displayMetrics.density).toInt()
        val cancel = Button(this).apply {
            text = "Cancel"
            setOnClickListener { finish() }
        }
        root.addView(cancel, FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.TOP or Gravity.START).apply {
            setMargins(margin, margin, margin, margin)
        })
        val prompt = TextView(this).apply {
            text = "Scan the QR code on the host’s Devices screen"
            textSize = 17f
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            setBackgroundColor(0xb8000000.toInt())
            setPadding(margin, margin, margin, margin)
        }
        root.addView(prompt, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.BOTTOM))
        setContentView(root)
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        maybeOpen()
    }

    override fun surfaceCreated(holder: SurfaceHolder) = Unit

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        ready = true
        maybeOpen()
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        ready = false
        closeCamera()
    }

    private fun maybeOpen() {
        if (!resumed || !ready || reader != null || isFinishing) return
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            unavailable()
            return
        }
        try {
            val source = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 2)
            reader = source
            source.setOnImageAvailableListener(::readFrame, worker)
            manager.openCamera(cameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (reader !== source || isFinishing) {
                        camera.close()
                        return
                    }
                    device = camera
                    startPreview(camera, source)
                }

                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    if (reader === source) unavailable()
                }

                override fun onError(camera: CameraDevice, error: Int) = onDisconnected(camera)
            }, main)
        } catch (_: Exception) {
            unavailable()
        }
    }

    @Suppress("DEPRECATION") // The list-based API supports Android 8.1.
    private fun startPreview(camera: CameraDevice, source: ImageReader) {
        try {
            val targets = listOf(preview.holder.surface, source.surface)
            val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                for (surface in targets) addTarget(surface)
                if (continuousFocus) {
                    set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                }
            }.build()
            camera.createCaptureSession(targets, object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (reader !== source || isFinishing) return
                    try {
                        session.setRepeatingRequest(request, null, main)
                    } catch (_: Exception) {
                        unavailable()
                    }
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    if (reader === source) unavailable()
                }
            }, main)
        } catch (_: Exception) {
            unavailable()
        }
    }

    // The worker owns the decoder and buffer. The Y plane has one byte per pixel,
    // but Android cameras can add padding to the end of every row.
    private val decoder = QRCodeReader()
    private val pixels by lazy { ByteArray(size.width * size.height) }
    private var nextFrame = 0L

    private fun readFrame(source: ImageReader) {
        try {
            val code = source.acquireLatestImage()?.use { frame ->
                val now = SystemClock.elapsedRealtime()
                if (now < nextFrame) return
                nextFrame = now + 120
                val plane = frame.planes[0]
                val buffer = plane.buffer
                val w = frame.width
                val h = frame.height
                for (y in 0 until h) {
                    buffer.position(y * plane.rowStride)
                    buffer.get(pixels, y * w, w)
                }
                val luminance = PlanarYUVLuminanceSource(pixels, w, h, 0, 0, w, h, false)
                decoder.decode(BinaryBitmap(HybridBinarizer(luminance))).text
            } ?: return
            main.post {
                if (reader === source && !isFinishing) {
                    setResult(RESULT_OK, Intent().putExtra(CODE, code))
                    finish()
                }
            }
        } catch (_: ReaderException) {
            // No complete QR code in this frame.
        } catch (_: Exception) {
            main.post { if (reader === source) unavailable() }
        } finally {
            decoder.reset()
        }
    }

    private fun unavailable() {
        if (isFinishing) return
        setResult(RESULT_FIRST_USER)
        finish()
    }

    private fun closeCamera() {
        val source = reader ?: return
        reader = null
        device?.close()
        device = null
        source.setOnImageAvailableListener(null, null)
        worker.post { source.close() }
    }

    override fun onPause() {
        resumed = false
        closeCamera()
        super.onPause()
    }

    override fun onDestroy() {
        thread.quitSafely()
        super.onDestroy()
    }
}
