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
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseDetector
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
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
    // ML Kit pose detector (v8 person gate). Created lazily, guarded so a
    // model/device failure degrades to marker-only instead of crashing.
    @Volatile private var poseDetector: PoseDetector? = null
    @Volatile private var poseInFlight: Boolean = false
    @Volatile private var lastPersons: List<Map<String, Any>> = emptyList()
    @Volatile private var lastPersonsTimestampMs: Long = 0L
    @Volatile private var personDetectionAvailable: Boolean = false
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
      try {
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
      } catch (_: Throwable) {
        try { result.error("VISION_ERROR", "vision unavailable", null) } catch (_: Throwable) {}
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
        try {
            // v9: providers removed from manifest, init ML Kit manually here
            // (camera start only, never at app launch), fully guarded.
            try { com.google.mlkit.common.MlKit.initialize(activity.applicationContext) } catch (_: Throwable) {}
            poseDetector = PoseDetection.getClient(
                PoseDetectorOptions.Builder()
                    .setDetectorMode(PoseDetectorOptions.STREAM_MODE)
                    .build()
            )
            personDetectionAvailable = true
        } catch (_: Throwable) {
            poseDetector = null
            personDetectionAvailable = false
        }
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

            fun emit() {
                val payload = mapOf(
                    "frameW" to w,
                    "frameH" to h,
                    "rotationDeg" to rot,
                    "analysisMs" to elapsedMs,
                    "fps" to smoothedFps,
                    "nativeAvailable" to (handle != 0L),
                    "markers" to markers,
                    "persons" to lastPersons,
                    "personsTimestampMs" to lastPersonsTimestampMs,
                    "personDetectionAvailable" to personDetectionAvailable,
                    "timestampMs" to now,
                )
                mainHandler.post {
                    if (running) {
                        eventSink?.success(payload)
                    }
                }
            }

            // ML Kit pose detection on the same frame. The ImageProxy must
            // stay open until ML Kit finishes, so emit+close happen in the
            // completion listener. One detection in flight at a time; if
            // busy, emit with the last known persons (Dart smooths 500ms).
            val detector = poseDetector
            val mediaImage = try { image.image } catch (_: Throwable) { null }
            if (detector != null && mediaImage != null && !poseInFlight) {
                poseInFlight = true
                try {
                    val input = InputImage.fromMediaImage(mediaImage, rot)
                    detector.process(input)
                        .addOnSuccessListener { pose ->
                            try {
                                lastPersons = poseToPersons(pose, w, h, rot)
                                lastPersonsTimestampMs = SystemClock.elapsedRealtime()
                            } catch (_: Throwable) {
                            }
                        }
                        .addOnFailureListener {
                            // Keep last persons; Dart smoothing expires them.
                        }
                        .addOnCompleteListener {
                            poseInFlight = false
                            try { emit() } catch (_: Throwable) {}
                            try { image.close() } catch (_: Throwable) {}
                        }
                    return
                } catch (_: Throwable) {
                    poseInFlight = false
                }
            }
            emit()
        } catch (_: Throwable) {
            // Never crash analyzer thread on malformed camera frames.
        } finally {
            // Closed here only when ML Kit did not take ownership above
            // (the async path returns before reaching this finally via
            // the completion listener closing the image; double-close is
            // guarded by CameraX, but avoid it by checking poseInFlight).
            if (!poseInFlight) {
                try { image.close() } catch (_: Throwable) {}
            }
        }
    }

    /**
     * Converts an ML Kit pose to display-normalized person boxes.
     * Landmarks arrive in upright (rotated) image coordinates; normalize
     * by the upright dimensions so Dart can use them directly on screen.
     */
    private fun poseToPersons(
        pose: com.google.mlkit.vision.pose.Pose,
        w: Int,
        h: Int,
        rot: Int,
    ): List<Map<String, Any>> {
        val uprightW = if (rot == 90 || rot == 270) h.toDouble() else w.toDouble()
        val uprightH = if (rot == 90 || rot == 270) w.toDouble() else h.toDouble()
        if (uprightW <= 0 || uprightH <= 0) return emptyList()
        val landmarks = pose.allPoseLandmarks.filter {
            it.inFrameLikelihood > 0.5f
        }
        // Need a real body: at least shoulders/hips visible.
        if (landmarks.size < 6) return emptyList()
        var minX = Double.MAX_VALUE
        var minY = Double.MAX_VALUE
        var maxX = -Double.MAX_VALUE
        var maxY = -Double.MAX_VALUE
        var confSum = 0.0
        for (lm in landmarks) {
            val x = lm.position.x / uprightW
            val y = lm.position.y / uprightH
            if (x < minX) minX = x
            if (y < minY) minY = y
            if (x > maxX) maxX = x
            if (y > maxY) maxY = y
            confSum += lm.inFrameLikelihood
        }
        // Tight body padding so empty air around a person does not register as a hit.
        val padX = 0.02
        val padY = 0.015
        val headTypes = setOf(
            com.google.mlkit.vision.pose.PoseLandmark.NOSE,
            com.google.mlkit.vision.pose.PoseLandmark.LEFT_EYE,
            com.google.mlkit.vision.pose.PoseLandmark.RIGHT_EYE,
            com.google.mlkit.vision.pose.PoseLandmark.LEFT_EAR,
            com.google.mlkit.vision.pose.PoseLandmark.RIGHT_EAR,
        )
        val head = landmarks.filter { it.landmarkType in headTypes }
        val headX = if (head.isEmpty()) -1.0
            else head.map { it.position.x / uprightW }.average()
        val headY = if (head.isEmpty()) -1.0
            else head.map { it.position.y / uprightH }.average()

        // Build anatomical capsule segments (torso, head, arms, legs) for exact
        // silhouette collision so empty air between outstretched limbs misses.
        fun lmPt(type: Int): Pair<Double, Double>? {
            val lm = pose.getPoseLandmark(type) ?: return null
            if (lm.inFrameLikelihood <= 0.5f) return null
            return Pair(lm.position.x / uprightW, lm.position.y / uprightH)
        }
        val lShoulder = lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_SHOULDER)
        val rShoulder = lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_SHOULDER)
        val lHip = lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_HIP)
        val rHip = lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_HIP)
        val shoulderWidth = if (lShoulder != null && rShoulder != null) {
            kotlin.math.hypot(lShoulder.first - rShoulder.first, lShoulder.second - rShoulder.second)
        } else {
            (maxX - minX) * 0.45
        }.coerceIn(0.05, 0.45)

        val segments = ArrayList<Map<String, Any>>()
        fun addSeg(a: Pair<Double, Double>?, b: Pair<Double, Double>?, r: Double) {
            if (a == null || b == null) return
            segments.add(
                mapOf(
                    "x1" to a.first,
                    "y1" to a.second,
                    "x2" to b.first,
                    "y2" to b.second,
                    "r" to r.coerceIn(0.015, 0.20),
                )
            )
        }
        if (headX >= 0 && headY >= 0) {
            val headPt = Pair(headX, headY)
            addSeg(headPt, headPt, (shoulderWidth * 0.34).coerceIn(0.03, 0.09))
        }
        // Central torso spine capsule spans shoulders to hips.
        if (lShoulder != null && rShoulder != null && lHip != null && rHip != null) {
            val midShoulder = Pair((lShoulder.first + rShoulder.first) * 0.5, (lShoulder.second + rShoulder.second) * 0.5)
            val midHip = Pair((lHip.first + rHip.first) * 0.5, (lHip.second + rHip.second) * 0.5)
            addSeg(midShoulder, midHip, (shoulderWidth * 0.52).coerceIn(0.04, 0.18))
            addSeg(lShoulder, rShoulder, (shoulderWidth * 0.18).coerceIn(0.02, 0.07))
            addSeg(lHip, rHip, (shoulderWidth * 0.20).coerceIn(0.02, 0.08))
        }
        val limbR = (shoulderWidth * 0.14).coerceIn(0.018, 0.06)
        val legR = (shoulderWidth * 0.18).coerceIn(0.022, 0.08)
        addSeg(lShoulder, lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_ELBOW), limbR)
        addSeg(lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_ELBOW), lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_WRIST), limbR)
        addSeg(rShoulder, lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_ELBOW), limbR)
        addSeg(lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_ELBOW), lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_WRIST), limbR)
        addSeg(lHip, lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_KNEE), legR)
        addSeg(lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_KNEE), lmPt(com.google.mlkit.vision.pose.PoseLandmark.LEFT_ANKLE), legR)
        addSeg(rHip, lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_KNEE), legR)
        addSeg(lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_KNEE), lmPt(com.google.mlkit.vision.pose.PoseLandmark.RIGHT_ANKLE), legR)

        return listOf(
            mapOf(
                "left" to (minX - padX).coerceIn(0.0, 1.0),
                "top" to (minY - padY).coerceIn(0.0, 1.0),
                "right" to (maxX + padX).coerceIn(0.0, 1.0),
                "bottom" to (maxY + padY).coerceIn(0.0, 1.0),
                "headX" to headX,
                "headY" to headY,
                "confidence" to (confSum / landmarks.size),
                "segments" to segments,
            )
        )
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
        try { poseDetector?.close() } catch (_: Throwable) {}
        poseDetector = null
        poseInFlight = false
        lastPersons = emptyList()
        lastPersonsTimestampMs = 0L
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
