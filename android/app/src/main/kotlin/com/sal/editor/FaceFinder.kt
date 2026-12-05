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
//
// WAVE 82 HARDENING — why this file was rewritten. On the
// feature's first real-phone run the whole APP closed by
// itself the moment the user tapped Make, with no error
// shown. The old version of this file ran the decode and
// the model call on its background thread with NO
// try/catch around them: any failure there — the model
// refusing to load, the decode running out of memory, the
// process() call itself throwing — escaped as an uncaught
// exception on that thread, and Android kills the whole
// process for an uncaught exception on ANY thread. A Dart
// error can be caught and shown; a native death cannot.
// So now:
//   * EVERY step on the background thread sits inside a
//     try/catch(Throwable): whatever goes wrong becomes a
//     named "detectorFailed" channel answer — the render
//     then frames the clip full-frame and the batch moves
//     on. Nothing on this thread can kill the app.
//   * The channel result is answered EXACTLY ONCE (an
//     AtomicBoolean guard): a second answer attempt on a
//     MethodChannel.Result throws, which would be another
//     way to die — the guard makes it a silent no-op.
//   * The frame is DOWNSAMPLED before the model sees it:
//     the decode samples down (and scales exactly if
//     needed) so the bitmap handed to ML Kit is never
//     larger than MAX_LONG_SIDE px on its long side. A
//     full-size 1080p (or 4K) bitmap was pure memory
//     pressure the reading never needed — a face box is
//     fractions, and fractions do not care about pixels.
//   * The detector is created PER CALL and closed when
//     its task completes (ML Kit's own lifecycle rule:
//     a detector is released with close() when the work
//     is done). The old shared detector was never closed,
//     and a detector left in a bad state by one failure
//     would have poisoned every later reading in the
//     batch; a fresh one per frame cannot.

package com.sal.editor

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

// The channel's working half: runs each "findFace" call
// off the platform thread (a model run must never block
// the UI), answering the Dart result on the main thread
// when the work lands. PersonSegmenter.kt's shape, for
// the same reasons — plus the wave-82 armour described
// in the file header.
object FaceFinder {

    // The background lane readings run on: ONE thread, so
    // two readings never fight over the model (a batch of
    // clips asks for its frames strictly one at a time
    // anyway).
    private val executor = Executors.newSingleThreadExecutor()

    // Posts a finished result back onto the main thread,
    // where MethodChannel results must be answered.
    private val mainHandler = Handler(Looper.getMainLooper())

    // The largest frame the model is ever handed, on its
    // long side (see the header): big enough to find a
    // face in, small enough to cost almost no memory.
    private const val MAX_LONG_SIDE = 480

    // Answers one "findFace" channel call: read the frame
    // at [imagePath] and answer the largest face's box as
    // fractions of the frame — or "found" false, or a
    // named error (see the file header for the codes).
    // NOTHING in here can throw out of the background
    // thread: every failure becomes an error answer.
    fun findFace(imagePath: String?, result: MethodChannel.Result) {
        // No path, no reading: a named refusal, never a
        // crash on an empty question.
        if (imagePath.isNullOrEmpty()) {
            result.error("badArgs", "A frame path is required", null)
            return
        }
        // The answer-once guard (see the header): the
        // first answer wins, any later attempt is dropped
        // instead of throwing on the channel.
        val answered = AtomicBoolean(false)
        // Answers a named error on the main thread, once.
        fun answerError(code: String, message: String) {
            mainHandler.post {
                if (answered.compareAndSet(false, true)) {
                    result.error(code, message, null)
                }
            }
        }
        // Answers the box (or the no-face answer) on the
        // main thread, once.
        fun answerSuccess(payload: Map<String, Any>) {
            mainHandler.post {
                if (answered.compareAndSet(false, true)) {
                    result.success(payload)
                }
            }
        }
        executor.execute {
            // The frame being read and the detector in
            // flight, held where the cleanup can reach
            // them whatever happens below.
            var bitmap: Bitmap? = null
            var detector: com.google.mlkit.vision.face.FaceDetector? = null
            try {
                // The frame as a bitmap, already
                // downsampled to the model's size (see
                // decodeDownsampled): the model's input,
                // and the fractions' size reference.
                bitmap = decodeDownsampled(imagePath)
                if (bitmap == null) {
                    answerError(
                        "imageFailed",
                        "The frame could not be read: $imagePath"
                    )
                    return@execute
                }
                // The frame's own (downsampled) size, for
                // the fractions: the detector's box speaks
                // this bitmap's pixels, and fractions of
                // it are fractions of the original frame —
                // the sampling kept the shape.
                val frameWidth = bitmap.width
                val frameHeight = bitmap.height
                // The model run itself: a FRESH detector
                // for this frame (FAST mode, no landmarks
                // or classification — the flow needs only
                // the box), closed when its task completes.
                val options = FaceDetectorOptions.Builder()
                    .setPerformanceMode(
                        FaceDetectorOptions.PERFORMANCE_MODE_FAST
                    )
                    .build()
                val created = FaceDetection.getClient(options)
                detector = created
                created.process(InputImage.fromBitmap(bitmap, 0))
                    .addOnSuccessListener(executor) { faces ->
                        // The box maths is wrapped like
                        // everything else on this thread:
                        // even a failure HERE becomes the
                        // named error, never an uncaught
                        // death (see the header).
                        try {
                            // The largest face wins: in a
                            // talking-head frame that is
                            // the speaker; a crowd's small
                            // faces must not pull the
                            // facecam away from them.
                            val largest = faces.maxByOrNull {
                                it.boundingBox.width() *
                                    it.boundingBox.height()
                            }
                            if (largest == null ||
                                frameWidth <= 0 || frameHeight <= 0
                            ) {
                                // No face stands in this
                                // frame.
                                answerSuccess(
                                    mapOf(
                                        "found" to false,
                                        "x" to 0.0,
                                        "y" to 0.0,
                                        "w" to 0.0,
                                        "h" to 0.0
                                    )
                                )
                            } else {
                                // The box as fractions of
                                // the frame: Dart's layout
                                // maths speaks fractions
                                // throughout.
                                val box = largest.boundingBox
                                answerSuccess(
                                    mapOf(
                                        "found" to true,
                                        "x" to box.left.toDouble() /
                                            frameWidth,
                                        "y" to box.top.toDouble() /
                                            frameHeight,
                                        "w" to box.width()
                                            .toDouble() /
                                            frameWidth,
                                        "h" to box.height()
                                            .toDouble() /
                                            frameHeight
                                    )
                                )
                            }
                        } catch (error: Throwable) {
                            answerError(
                                "detectorFailed",
                                error.message ?: error.toString()
                            )
                        }
                    }
                    .addOnFailureListener(executor) { error ->
                        // The model itself refused: its
                        // real words, named.
                        answerError(
                            "detectorFailed",
                            error.message ?: error.toString()
                        )
                    }
                    .addOnCompleteListener(executor) {
                        // The lifecycle rule: the detector
                        // is released now its work is done,
                        // and the frame bitmap with it. A
                        // close that itself fails changes
                        // nothing — the answer already went.
                        try {
                            created.close()
                        } catch (_: Throwable) {
                            // Already closed: nothing to do.
                        }
                        try {
                            bitmap?.recycle()
                        } catch (_: Throwable) {
                            // Already recycled: nothing to do.
                        }
                    }
            } catch (error: Throwable) {
                // ANY failure above — the decode, the
                // model load, the process() call itself —
                // becomes a named error answer (see the
                // header). This catch is the difference
                // between a clip framed full-frame and the
                // whole app closing on the user's phone.
                try {
                    detector?.close()
                } catch (_: Throwable) {
                    // Nothing to close cleanly: move on.
                }
                try {
                    bitmap?.recycle()
                } catch (_: Throwable) {
                    // Nothing to recycle cleanly: move on.
                }
                answerError(
                    "detectorFailed",
                    error.message ?: error.toString()
                )
            }
        }
    }

    // Reads the frame at [path] as a bitmap no larger
    // than MAX_LONG_SIDE px on its long side: the bounds
    // are read first and the decode samples down by a
    // power of two (so a huge frame is never fully
    // decoded into memory at all), then an exact scale
    // finishes the job when sampling alone landed above
    // the cap. Null when the file cannot be read as an
    // image at all. May throw on a hard failure (an
    // OutOfMemoryError above all) — the caller catches
    // Throwable and turns it into the named error.
    private fun decodeDownsampled(path: String): Bitmap? {
        // The frame's true size, without decoding it.
        val bounds = BitmapFactory.Options()
        bounds.inJustDecodeBounds = true
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            return null
        }
        // The sampling: the largest power of two that
        // keeps the decoded long side at or over the cap
        // (the exact scale below then lands it on the
        // cap, never under half of it).
        var sample = 1
        val longSide = max(bounds.outWidth, bounds.outHeight)
        while (longSide / (sample * 2) >= MAX_LONG_SIDE) {
            sample *= 2
        }
        // The decode itself, at that sampling.
        val options = BitmapFactory.Options()
        options.inSampleSize = sample
        var decoded = BitmapFactory.decodeFile(path, options)
            ?: return null
        // The exact cap, when sampling landed above it.
        val decodedLong = max(decoded.width, decoded.height)
        if (decodedLong > MAX_LONG_SIDE) {
            val scale = MAX_LONG_SIDE.toFloat() / decodedLong
            val scaled = Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * scale).roundToInt()
                    .coerceAtLeast(1),
                (decoded.height * scale).roundToInt()
                    .coerceAtLeast(1),
                true
            )
            if (scaled != decoded) {
                decoded.recycle()
                decoded = scaled
            }
        }
        return decoded
    }
}
