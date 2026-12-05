// PersonSegmenter.kt — Person Cutout's eyes (wave 73): the
// native half of the "editor/cutout" platform channel (see
// MainActivity.kt and lib/engine/person_segmenter.dart).
//
// Why this exists: Person Cutout keeps the person in a clip
// and replaces the background. The person/background split
// is read by Google ML Kit's Selfie Segmentation, which
// runs ON THE PHONE: the model ships inside the app (the
// com.google.mlkit:segmentation-selfie artifact bundles
// it), no frame is ever uploaded, and there is no account
// or API key anywhere in the flow. Dart hands over one
// still frame's path; this side answers with a grayscale
// mask PNG written at the asked path (white = person,
// black = background, grey = the soft edge between) plus
// the share of the frame the person covers — the fact
// Dart's "is anyone in this frame" decision is made from
// (models/cutout_settings.dart). The composite that uses
// the masks is ffmpeg's (alphamerge), so this file knows
// nothing about backgrounds, and Dart knows nothing about
// ML Kit.
//
// The channel contract:
//   method "segment", arguments {"imagePath", "maskPath"}
//   success: {"width", "height", "personFraction"}
//   failure: a PlatformException whose CODE names the
//   failure ("badArgs", "imageFailed", "segmenterFailed")
//   — Dart turns each into its own SegmenterException, so
//   the user always sees the real reason (LESSONS.md
//   rule 3).

package com.sal.editor

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

// The channel's working half: owns the one shared ML Kit
// segmenter and runs each "segment" call off the platform
// thread (a model run must never block the UI), answering
// the Dart result on the main thread when the work lands.
object PersonSegmenter {

    // The background lane readings run on: ONE thread, so
    // two readings never fight over the model (a video bake
    // asks for its frames strictly one at a time anyway).
    private val executor = Executors.newSingleThreadExecutor()

    // Posts a finished result back onto the main thread,
    // where MethodChannel results must be answered.
    private val mainHandler = Handler(Looper.getMainLooper())

    // The one ML Kit segmenter for the whole process:
    // creating it loads the model, which is far too costly
    // to repeat per frame. Created lazily on first use.
    @Volatile
    private var segmenter: Segmenter? = null

    // The shared segmenter, built on first use
    // (double-checked: the volatile read is the fast path,
    // the synchronized block the guarantee). SINGLE_IMAGE
    // mode: every frame is judged on its own — a bake
    // decides per frame whether a person is in it, and a
    // stream mode's memory of the last frame would blur
    // exactly that line.
    private fun ensureSegmenter(): Segmenter {
        segmenter?.let { return it }
        synchronized(this) {
            segmenter?.let { return it }
            val options = SelfieSegmenterOptions.Builder()
                .setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE)
                .build()
            val created = Segmentation.getClient(options)
            segmenter = created
            return created
        }
    }

    // Answers one "segment" channel call: read the frame at
    // [imagePath], write its mask PNG at [maskPath], and
    // answer the mask's facts — or a named error (see the
    // file header for the codes).
    fun segment(imagePath: String?, maskPath: String?, result: MethodChannel.Result) {
        // No paths, no reading: a named refusal, never a
        // crash on an empty question.
        if (imagePath.isNullOrEmpty() || maskPath.isNullOrEmpty()) {
            result.error("badArgs", "A frame path and a mask path are both required", null)
            return
        }
        executor.execute {
            // The frame as a bitmap: the model's input, and
            // the mask's size reference.
            val bitmap = BitmapFactory.decodeFile(imagePath)
            if (bitmap == null) {
                mainHandler.post {
                    result.error("imageFailed", "The frame could not be read: $imagePath", null)
                }
                return@execute
            }
            // The model run itself. Its listeners are given
            // this lane's executor, so the mask writing below
            // also happens off the main thread; only the
            // channel answer hops back to it.
            ensureSegmenter().process(InputImage.fromBitmap(bitmap, 0))
                .addOnSuccessListener(executor) { mask ->
                    try {
                        // The mask IS the answer (Segmenter
                        // .process returns the SegmentationMask
                        // itself): one confidence float per
                        // pixel, row by row, plus its size.
                        val width = mask.width
                        val height = mask.height
                        val total = width * height
                        val buffer = mask.buffer
                        buffer.rewind()
                        // The mask PNG's pixels and the
                        // person count, from the same pass:
                        // grey = confidence as brightness;
                        // a pixel counts as person at or over
                        // half confidence (the threshold Dart's
                        // personFraction contract states).
                        val pixels = IntArray(total)
                        var personPixels = 0
                        for (i in 0 until total) {
                            val confidence = buffer.float.coerceIn(0f, 1f)
                            val grey = (confidence * 255f).toInt()
                            pixels[i] = Color.rgb(grey, grey, grey)
                            if (confidence >= 0.5f) personPixels++
                        }
                        // Write the mask PNG the composite
                        // will read (its parent folder is the
                        // bake's own work folder, already made).
                        val maskBitmap =
                            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                        maskBitmap.setPixels(pixels, 0, width, 0, 0, width, height)
                        FileOutputStream(File(maskPath)).use { out ->
                            maskBitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                        }
                        maskBitmap.recycle()
                        bitmap.recycle()
                        // The person's share of the frame.
                        val fraction =
                            if (total > 0) personPixels.toDouble() / total else 0.0
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "width" to width,
                                    "height" to height,
                                    "personFraction" to fraction
                                )
                            )
                        }
                    } catch (error: Throwable) {
                        // The mask could not be written or
                        // read: the real words, named.
                        mainHandler.post {
                            result.error(
                                "segmenterFailed",
                                error.message ?: error.toString(),
                                null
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
                            "segmenterFailed",
                            error.message ?: error.toString(),
                            null
                        )
                    }
                }
        }
    }
}
