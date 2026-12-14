package org.mihrab.mihrab_native

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Size
import android.view.Surface
import io.flutter.view.TextureRegistry

// Live camera for scanning the pairing QR code (Capacitor: getUserMedia + jsQR in local-sync-ui.js), with the
// platform's Camera2 only. The preview goes to a Flutter texture; the latest frame's luminance (Y plane, already
// greyscale) is kept for Dart, which hands it to the Rust reader. Nothing is stored or sent anywhere.
class MihrabQrCamera(private val context: Context, private val textures: TextureRegistry) {
    private var thread: HandlerThread? = null
    private var handler: Handler? = null
    private var device: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var entry: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null

    @Volatile private var frame: ByteArray? = null
    @Volatile private var frameW = 0
    @Volatile private var frameH = 0

    interface Done {
        fun ok(value: Map<String, Any>)
        fun fail(message: String)
    }

    @SuppressLint("MissingPermission")
    fun start(done: Done) {
        stop()
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val id = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        } ?: manager.cameraIdList.firstOrNull() ?: return done.fail("no-camera")
        val chars = manager.getCameraCharacteristics(id)
        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) ?: return done.fail("no-camera")
        // Preview near 1280x720; frames for reading near 960x720 (enough for a code that fills the frame).
        fun pick(sizes: Array<Size>, w: Int, h: Int) = sizes.minByOrNull { Math.abs(it.width * it.height - w * h) } ?: Size(w, h)
        val preview = pick(map.getOutputSizes(android.graphics.SurfaceTexture::class.java), 1280, 720)
        val scan = pick(map.getOutputSizes(ImageFormat.YUV_420_888), 960, 720)

        val t = HandlerThread("mihrab-qr").also { it.start() }
        thread = t
        val h = Handler(t.looper)
        handler = h
        val e = textures.createSurfaceTexture()
        entry = e
        e.surfaceTexture().setDefaultBufferSize(preview.width, preview.height)
        val previewSurface = Surface(e.surfaceTexture())
        surface = previewSurface
        val r = ImageReader.newInstance(scan.width, scan.height, ImageFormat.YUV_420_888, 2)
        reader = r
        r.setOnImageAvailableListener({ ir ->
            val image = ir.acquireLatestImage() ?: return@setOnImageAvailableListener
            try {
                val plane = image.planes[0]
                val w = image.width
                val hgt = image.height
                val out = ByteArray(w * hgt)
                val buf = plane.buffer
                val stride = plane.rowStride
                for (y in 0 until hgt) {
                    buf.position(y * stride)
                    buf.get(out, y * w, w)
                }
                frameW = w
                frameH = hgt
                frame = out
            } catch (_: Exception) {
            } finally {
                image.close()
            }
        }, h)

        manager.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(camera: CameraDevice) {
                device = camera
                @Suppress("DEPRECATION")
                camera.createCaptureSession(listOf(previewSurface, r.surface), object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        session = s
                        val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                            addTarget(previewSurface)
                            addTarget(r.surface)
                            set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                        }
                        s.setRepeatingRequest(request.build(), null, h)
                        done.ok(
                            mapOf(
                                "textureId" to e.id(),
                                "width" to preview.width,
                                "height" to preview.height,
                                "rotation" to (chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90),
                            ),
                        )
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) = done.fail("configure")
                }, h)
            }

            override fun onDisconnected(camera: CameraDevice) {
                camera.close()
            }

            override fun onError(camera: CameraDevice, error: Int) {
                camera.close()
                done.fail("camera-$error")
            }
        }, h)
    }

    /** The latest frame since the last call, or null. */
    fun takeFrame(): Map<String, Any>? {
        val f = frame ?: return null
        frame = null
        return mapOf("width" to frameW, "height" to frameH, "bytes" to f)
    }

    fun stop() {
        runCatching { session?.close() }
        runCatching { device?.close() }
        runCatching { reader?.close() }
        runCatching { surface?.release() }
        runCatching { entry?.release() }
        thread?.quitSafely()
        session = null; device = null; reader = null; surface = null; entry = null; thread = null; handler = null
        frame = null
    }
}
