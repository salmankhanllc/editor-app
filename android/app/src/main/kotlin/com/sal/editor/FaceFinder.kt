// FaceFinder.kt — Direct Clips' eyes (wave 80): the native
// half of the "editor/faces" platform channel (see
// MainActivity.kt and lib/engine/face_finder.dart).
//
// Why this exists: a made clip frames a talking-head video
// the GTA6 way — the speaker's face in a facecam on top,
// the main frame below — when a face stands in the source.
// The face's place is read by Google ML Kit's Face
// Detection, which runs ON THE PHONE: the model ships
// inside the app (the com.google.mlkit:face-detection
// artifact bundles it), no frame is ever uploaded, and
// there is no account or API key anywhere in the flow.
// Dart hands over one still frame's path; this side
// answers with the LARGEST face's box as fractions of the
// frame (so Dart's layout maths never deals in pixels), or
// "found" false when no face stands in the frame. Only the
// box is read — no identity, no landmarks, nothing is kept.
//
// The channel contract:
//   method "findFace", arguments {"imagePath"}
//   success: {"found", "x", "y", "w", "h"} — the box
//   fields are fractions of the frame and are only
//   meaningful when "found" is true.
//   failure: a PlatformException whose CODE names the
//   failure ("badArgs", "imageFailed", "detectorFailed")
//   — Dart turns each into its own FaceFinderException, so
//   the render falls back to the full-frame framing with
//   the real reason known (LESSONS.md rule 3).

package com.sal.editor

import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

// The channel's working half: owns the one shared ML Kit
// face detector and runs each "findFace" call off the
// platform thread (a model run must never block the UI),
// answering the Dart result on the main thread when the
// work lands. PersonSegmenter.kt's shape, for the same
// reasons.
object FaceFinder {

    // The background lane readings run on: ONE thread, so
    // two readings never fight over the model (a batch of
    // clips asks for its frames strictly one at a time
    // anyway).
    private val executor = Executors.newSingleThreadExecutor()

    // Posts a finished result back onto the main thread,
    // where MethodChannel results must be answered.
    private val mainHandler = Handler(Looper.getMainLooper())

    // The one ML Kit detector for the whole process:
    // creating it loads the model, which is far too costly
    // to repeat per frame. Created lazily on first use.
    @Volatile
    private var detector: FaceDetector? = null

    // The shared detector, built on first use
    // (double-checked: the volatile read is the fast path,
    // the synchronized block the guarantee). FAST mode and
    // no landmarks or classification: the flow needs only
    // the box, and asks for nothing more.
    private fun ensureDetector(): FaceDetector {
        detector?.let { return it }
        synchronized(this) {
            detector?.let { return it }
            val options = FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .build()
            val created = FaceDetection.getClient(options)
            detector = created
            return created
        }
    }

    // Answers one "findFace" channel call: read the frame
    // at [imagePath] and answer the largest face's box as
    // fractions of the frame — or "found" false, or a
    // named error (see the file header for the codes).
    fun findFace(imagePath: String?, result: MethodChannel.Result) {
        // No path, no reading: a named refusal, never a
        // crash on an empty question.
        if (imagePath.isNullOrEmpty()) {
            result.error("badArgs", "A frame path is required", null)
            return
        }
        executor.execute {
            // The frame as a bitmap: the model's input, and
            // the fractions' size reference.
            val bitmap = BitmapFactory.decodeFile(imagePath)
            if (bitmap == null) {
                mainHandler.post {
                    result.error("imageFailed", "The frame could not be read: $imagePath", null)
                }
                return@execute
            }
            // The frame's own size, for the fractions.
            val frameWidth = bitmap.width
            val frameHeight = bitmap.height
            // The model run itself. Its listeners are given
            // this lane's executor, so the box maths below
            // also happens off the main thread; only the
            // channel answer hops back to it.
            ensureDetector().process(InputImage.fromBitmap(bitmap, 0))
                .addOnSuccessListener(executor) { faces ->
                    bitmap.recycle()
                    // The largest face wins: in a talking-head
                    // frame that is the speaker; a crowd's
                    // small faces must not pull the facecam
                    // away from them.
                    val largest = faces.maxByOrNull {
                        it.boundingBox.width() * it.boundingBox.height()
                    }
                    mainHandler.post {
                        if (largest == null || frameWidth <= 0 || frameHeight <= 0) {
                            // No face stands in this frame.
                            result.success(
                                mapOf(
                                    "found" to false,
                                    "x" to 0.0,
                                    "y" to 0.0,
                                    "w" to 0.0,
                                    "h" to 0.0
                                )
                            )
                        } else {
                            // The box as fractions of the
                            // frame: Dart's layout maths
                            // speaks fractions throughout.
                            val box = largest.boundingBox
                            result.success(
                                mapOf(
                                    "found" to true,
                                    "x" to box.left.toDouble() / frameWidth,
                                    "y" to box.top.toDouble() / frameHeight,
                                    "w" to box.width().toDouble() / frameWidth,
                                    "h" to box.height().toDouble() / frameHeight
                                )
                            )
                        }
                    }
                }
                .addOnFailureListener(executor) { error ->
                    // The model itself refused: its real
                    // words, named.
                    bitmap.recycle()
                    mainHandler.post {
                        result.error(
                            "detectorFailed",
                            error.message ?: error.toString(),
                            null
                        )
                    }
                }
        }
    }
}
