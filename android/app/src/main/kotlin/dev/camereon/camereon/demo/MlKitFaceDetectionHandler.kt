package dev.camereon.camereon.demo

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceContour
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/** One in-flight request. Images never touch disk; no Gemma dependencies. */
class MlKitFaceDetectionHandler(messenger: BinaryMessenger) {
    companion object {
        // Outlines cost one extra inference per face; past this many faces the
        // rest keep the oval.
        private const val MAX_OUTLINES = 12
        // Smaller faces give unreliable outlines; they keep the oval.
        private const val MIN_OUTLINE_FACE = 48
    }

    private val channel = MethodChannel(messenger, "dev.camereon/face_detection")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var closed = false
    private var busy = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "detect") {
                result.notImplemented()
            } else if (closed || busy) {
                result.error("busy", "Face detector unavailable", null)
            } else {
                val bytes = call.argument<ByteArray>("bytes")
                val width = call.argument<Int>("width") ?: 0
                val height = call.argument<Int>("height") ?: 0
                // Smallest head width as a fraction of the image width. 0.02 found
                // four more faces than 0.05 in a crowded gallery photo (1600px input).
                val minFaceSize = (call.argument<Double>("minFaceSize") ?: 0.02).toFloat()
                if (bytes == null || bytes.size > 128 * 1024 * 1024 ||
                    width <= 0 || height <= 0 || width.toLong() * height > 25000000 ||
                    !minFaceSize.isFinite() || minFaceSize <= 0f || minFaceSize > 1f) {
                    result.error("invalidImage", "Invalid source image", null)
                } else {
                    busy = true
                    worker.execute { detect(bytes, width, height, minFaceSize, result) }
                }
            }
        }
    }

    private fun detect(bytes: ByteArray, width: Int, height: Int, minFaceSize: Float, result: MethodChannel.Result) {
        var bitmap: Bitmap? = null
        var detector: com.google.mlkit.vision.face.FaceDetector? = null
        var outlines: com.google.mlkit.vision.face.FaceDetector? = null
        try {
            detector = FaceDetection.getClient(FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setMinFaceSize(minFaceSize)
            .build())
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            require(bounds.outWidth == width && bounds.outHeight == height)
            val options = BitmapFactory.Options().apply { inSampleSize = 1 }
            while (max(width, height) / options.inSampleSize > 3200) options.inSampleSize *= 2
            val decoded = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options))
            bitmap = decoded
            val scale = minOf(1.0, 1600.0 / max(decoded.width, decoded.height))
            if (scale < 1.0) {
                bitmap = Bitmap.createScaledBitmap(decoded,
                    max(1, (decoded.width * scale).roundToInt()),
                    max(1, (decoded.height * scale).roundToInt()), true)
                if (bitmap !== decoded) decoded.recycle()
            }
            val input = requireNotNull(bitmap)
            if (closed) throw IllegalStateException("Closed")
            val faces = com.google.android.gms.tasks.Tasks.await(
                detector.process(InputImage.fromBitmap(input, 0)))
            // ML Kit outlines only the most prominent face in an image, so ask
            // again on a crop around each face.
            val outliner = FaceDetection.getClient(FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                .setContourMode(FaceDetectorOptions.CONTOUR_MODE_ALL)
                .setMinFaceSize(0.25f)
                .build())
            outlines = outliner
            val response = mapOf(
                "width" to input.width, "height" to input.height,
                "faces" to faces.mapIndexed { index, face ->
                    val r = face.boundingBox
                    val outline = if (index < MAX_OUTLINES && !closed) {
                        try {
                            outline(input, r, outliner)
                        } catch (_: Exception) {
                            null
                        }
                    } else {
                        null
                    }
                    mapOf(
                        "bounds" to listOf(r.left, r.top, r.right, r.bottom),
                        "contour" to outline,
                    )
                })
            main.post { busy = false; if (!closed) result.success(response) }
        } catch (_: Throwable) {
            main.post { busy = false; if (!closed) result.error("detectionFailed", "Face detection failed", null) }
        } finally {
            bitmap?.recycle()
            detector?.close()
            outlines?.close()
        }
    }

    /** The face outline as x0, y0, x1, y1… in [input] pixels, or null. */
    private fun outline(
        input: Bitmap,
        face: Rect,
        detector: com.google.mlkit.vision.face.FaceDetector,
    ): List<Float>? {
        if (minOf(face.width(), face.height()) < MIN_OUTLINE_FACE) return null
        // The face in the middle, with room for the detector to see the head.
        val padX = face.width() * 4 / 10
        val padY = face.height() * 4 / 10
        val crop = Rect(
            maxOf(0, face.left - padX), maxOf(0, face.top - padY),
            minOf(input.width, face.right + padX), minOf(input.height, face.bottom + padY),
        )
        if (crop.width() < MIN_OUTLINE_FACE || crop.height() < MIN_OUTLINE_FACE) return null
        val part = Bitmap.createBitmap(input, crop.left, crop.top, crop.width(), crop.height())
        try {
            val expected = Rect(face).apply { offset(-crop.left, -crop.top) }
            val found: Face = com.google.android.gms.tasks.Tasks.await(
                detector.process(InputImage.fromBitmap(part, 0)))
                .filter { Rect.intersects(it.boundingBox, expected) }
                .minByOrNull {
                    val dx = it.boundingBox.exactCenterX() - expected.exactCenterX()
                    val dy = it.boundingBox.exactCenterY() - expected.exactCenterY()
                    dx * dx + dy * dy
                } ?: return null
            val points = found.getContour(FaceContour.FACE)?.points ?: return null
            if (points.size < 10) return null
            return points.flatMap { listOf(it.x + crop.left, it.y + crop.top) }
        } finally {
            if (part !== input) part.recycle()
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        // Let in-flight inference finish before releasing its image and detector.
        worker.shutdown()
    }
}
