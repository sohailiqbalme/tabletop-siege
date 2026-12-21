package com.tabletopsiege.tabletop_siege

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.atan

/**
 * Native CameraX + AprilTag C/JNI vision controller backed by a Flutter SurfaceTexture.
 *
 * Full camera frames NEVER cross Platform Channels: preview renders straight onto
 * Flutter's Texture, ImageAnalysis Y-plane feeds JNI directly, and only compact
 * detection metadata maps are pushed over the EventChannel.
 */
class NativeVisionController(
    private val activity: Activity,
    private val flutterEngine: FlutterEngine,
) : LifecycleOwner, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val lifecycleRegistry = LifecycleRegistry(this)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var executor: ExecutorService? = null
    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var cameraProvider: ProcessCameraProvider? = null
    private var eventSink: EventChannel.EventSink? = null

    private val nativeLock = Any()
    @Volatile private var detectorHandle: Long = 0L
    @Volatile private var running: Boolean = false
    @Volatile private var targetFps: Int = 12
    @Volatile private var fovDeg: Double = 60.0
    @Volatile private var tagSizeMeters: Double = 0.16
    @Volatile private var minMargin: Float = 25.0f
    @Volatile private var registeredIds: Set<Int> = emptySet()

    private var lastAnalyzedMs: Long = 0L
    private var smoothedFps: Double = 0.0
    private var lastFrameEmitMs: Long = 0L

    private val methodChannel = MethodChannel(
        flutterEngine.dartExecutor.binaryMessenger,
        "siege/vision",
    )
    private val eventChannel = EventChannel(
        flutterEngine.dartExecutor.binaryMessenger,
        "siege/vision_events",
    )

    private external fun nativeCreate(quadDecimate: Float, threads: Int): Long
    private external fun nativeDestroy(handle: Long)
    private external fun nativeDetect(
        handle: Long,
        yBuffer: ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        pixelStride: Int,
        fovDeg: Double,
        tagSizeMeters: Double,
        minMargin: Float,
    ): DoubleArray

    init {
        lifecycleRegistry.currentState = Lifecycle.State.CREATED
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override val lifecycle: Lifecycle
        get() = lifecycleRegistry

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isNativeAvailable" -> result.success(nativeLibraryLoaded)
            "start" -> {
                val args = call.arguments as? Map<*, *>
                targetFps = ((args?.get("targetFps") as? Number)?.toInt() ?: 12).coerceIn(4, 24)
                fovDeg = ((args?.get("fovDeg") as? Number)?.toDouble() ?: 60.0).coerceIn(30.0, 110.0)
                tagSizeMeters = ((args?.get("tagSizeMeters") as? Number)?.toDouble() ?: 0.16).coerceIn(0.03, 1.0)
                minMargin = ((args?.get("minMargin") as? Number)?.toFloat() ?: 25.0f).coerceIn(5.0f, 120.0f)
                val decimate = ((args?.get("quadDecimate") as? Number)?.toFloat() ?: 2.0f).coerceIn(1.0f, 4.0f)
                val threads = ((args?.get("threads") as? Number)?.toInt() ?: 2).coerceIn(1, 4)
                val ids = (args?.get("registeredIds") as? List<*>)
                    ?.mapNotNull { (it as? Number)?.toInt() }
                    ?.toSet() ?: emptySet()
                registeredIds = ids
                startCamera(decimate, threads, result)
            }
            "setRegisteredIds" -> {
                val ids = (call.arguments as? List<*>)
                    ?.mapNotNull { (it as? Number)?.toInt() }
                    ?.toSet() ?: emptySet()
                registeredIds = ids
                result.success(null)
            }
            "setTargetFps" -> {
                targetFps = ((call.arguments as? Number)?.toInt() ?: 12).coerceIn(4, 24)
                result.success(null)
            }
            "stop" -> {
                stopCamera()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startCamera(decimate: Float, threads: Int, result: MethodChannel.Result) {
        stopCamera()

        val entry = flutterEngine.renderer.createSurfaceTexture()
        textureEntry = entry
        val surfaceTexture = entry.surfaceTexture()
        surfaceTexture.setDefaultBufferSize(1280, 720)

        if (nativeLibraryLoaded) {
            try {
                detectorHandle = nativeCreate(decimate, threads)
            } catch (_: Throwable) {
                detectorHandle = 0L
            }
        }

        executor = Executors.newSingleThreadExecutor()
        lifecycleRegistry.currentState = Lifecycle.State.STARTED

        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            try {
                val provider = future.get()
                cameraProvider = provider

                val previewSelector = ResolutionSelector.Builder()
                    .setResolutionStrategy(
                        ResolutionStrategy(
                            Size(1280, 720),
                            ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
                        )
                    )
                    .build()

                val preview = Preview.Builder()
                    .setResolutionSelector(previewSelector)
                    .build()
                    .also { p ->
                        p.setSurfaceProvider { request ->
                            val sz = request.resolution
                            surfaceTexture.setDefaultBufferSize(sz.width, sz.height)
                            val surface = Surface(surfaceTexture)
                            request.provideSurface(surface, ContextCompat.getMainExecutor(activity)) {
                                surface.release()
                            }
                        }
                    }

                val analysisSelector = ResolutionSelector.Builder()
                    .setResolutionStrategy(
                        ResolutionStrategy(
                            Size(640, 480),
                            ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
                        )
                    )
                    .build()

                val analysis = ImageAnalysis.Builder()
                    .setResolutionSelector(analysisSelector)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .build()
                    .also { a ->
                        val exec = executor
                        if (exec != null) {
                            a.setAnalyzer(exec, ::analyzeFrame)
                        }
                    }

                val selector = if (provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) {
                    CameraSelector.DEFAULT_BACK_CAMERA
                } else {
                    CameraSelector.DEFAULT_FRONT_CAMERA
                }

                provider.unbindAll()
                provider.bindToLifecycle(this, selector, preview, analysis)
                lifecycleRegistry.currentState = Lifecycle.State.RESUMED
                running = true

                result.success(
                    mapOf(
                        "textureId" to entry.id(),
                        "frameWidth" to 640,
                        "frameHeight" to 480,
                        "nativeAvailable" to (detectorHandle != 0L),
                    )
                )
            } catch (e: Exception) {
                stopCamera()
                result.error("CAMERA_INIT_FAILED", e.message ?: "CameraX bind failed", null)
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    private fun analyzeFrame(image: ImageProxy) {
        try {
            if (!running) return
            val now = SystemClock.elapsedRealtime()
            val minIntervalMs = (1000.0 / targetFps.coerceIn(4, 24)).toLong()
            if (now - lastAnalyzedMs < minIntervalMs) return
            lastAnalyzedMs = now

            val handle = detectorHandle
            val yPlane = image.planes.firstOrNull() ?: return
            val w = image.width
            val h = image.height
            val rot = image.imageInfo.rotationDegrees

            val startNs = SystemClock.elapsedRealtimeNanos()
            val raw: DoubleArray = synchronized(nativeLock) {
                val activeHandle = detectorHandle
                if (running && activeHandle != 0L) {
                    nativeDetect(
                        activeHandle,
                        yPlane.buffer,
                        w,
                        h,
                        yPlane.rowStride,
                        yPlane.pixelStride,
                        fovDeg,
                        tagSizeMeters,
                        minMargin,
                    )
                } else {
                    DoubleArray(0)
                }
            }
            val elapsedMs = (SystemClock.elapsedRealtimeNanos() - startNs) / 1_000_000.0

            val dt = if (lastFrameEmitMs > 0) (now - lastFrameEmitMs).coerceAtLeast(1) else minIntervalMs
            lastFrameEmitMs = now
            val instFps = 1000.0 / dt
            smoothedFps = if (smoothedFps == 0.0) instFps else (smoothedFps * 0.75 + instFps * 0.25)

            val halfW = w * 0.5
            val halfH = h * 0.5
            val focalPx = halfW / Math.tan(Math.toRadians(fovDeg * 0.5))
            val reg = registeredIds

            val markers = ArrayList<Map<String, Any>>()
            var i = 0
            while (i + 13 < raw.size) {
                val id = raw[i].toInt()
                val margin = raw[i + 2]
                val cx = raw[i + 3]
                val cy = raw[i + 4]
                val yawDeg = Math.toDegrees(atan((cx - halfW) / focalPx))
                val pitchDeg = Math.toDegrees(atan((halfH - cy) / focalPx))
                val dist = raw[i + 13]
                val corners = listOf(
                    raw[i + 5] / w, raw[i + 6] / h,
                    raw[i + 7] / w, raw[i + 8] / h,
                    raw[i + 9] / w, raw[i + 10] / h,
                    raw[i + 11] / w, raw[i + 12] / h,
                )
                markers.add(
                    mapOf(
                        "id" to id,
                        "registered" to reg.contains(id),
                        "margin" to margin,
                        "cx" to (cx / w),
                        "cy" to (cy / h),
                        "corners" to corners,
                        "yawDeg" to yawDeg,
                        "pitchDeg" to pitchDeg,
                        "distMeters" to dist,
                    )
                )
                i += 14
            }

            val payload = mapOf(
                "frameW" to w,
                "frameH" to h,
                "rotationDeg" to rot,
                "analysisMs" to elapsedMs,
                "fps" to smoothedFps,
                "nativeAvailable" to (handle != 0L),
                "markers" to markers,
                "timestampMs" to now,
            )

            mainHandler.post {
                if (running) {
                    eventSink?.success(payload)
                }
            }
        } catch (_: Throwable) {
            // Never crash analyzer thread on malformed camera frames.
        } finally {
            image.close()
        }
    }

    fun stopCamera() {
        running = false
        try {
            cameraProvider?.unbindAll()
        } catch (_: Exception) {
        }
        cameraProvider = null
        if (lifecycleRegistry.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            lifecycleRegistry.currentState = Lifecycle.State.CREATED
        }
        textureEntry?.release()
        textureEntry = null
        executor?.shutdown()
        executor = null
        synchronized(nativeLock) {
            val h = detectorHandle
            detectorHandle = 0L
            if (h != 0L) {
                try {
                    nativeDestroy(h)
                } catch (_: Throwable) {
                }
            }
        }
        lastAnalyzedMs = 0L
        lastFrameEmitMs = 0L
        smoothedFps = 0.0
    }

    fun dispose() {
        stopCamera()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        lifecycleRegistry.currentState = Lifecycle.State.DESTROYED
    }

    companion object {
        val nativeLibraryLoaded: Boolean = try {
            System.loadLibrary("apriltag_jni")
            true
        } catch (_: Throwable) {
            false
        }
    }
}
