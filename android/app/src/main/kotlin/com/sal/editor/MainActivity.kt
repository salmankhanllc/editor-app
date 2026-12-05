// MainActivity.kt — the app's Android activity.
//
// Besides Flutter's own startup, this file hosts five platform channels:
//
//   - "editor/installer" (in-app Updates): Dart downloads a new APK
//     (see lib/updates/), then asks here to open Android's system
//     installer for it.
//   - "editor/media" (export delivery): Dart renders an export into
//     the app's private temp folder, then asks here to save it into
//     the phone's Gallery (Movies/Editor album for videos,
//     Pictures/Editor for finished photos and GIFs) or its Music
//     library (Music/Editor for audio-only exports), to open the
//     Android share chooser for it, and to hand a video straight
//     to the TikTok app for posting (see lib/storage/media_saver.dart).
//   - "editor/storage" (app storage): Dart asks for the app's
//     private files directory, so imported files that must outlive
//     any cache (today: .cube LUTs, see lib/storage/lut_store.dart)
//     can be copied somewhere permanent.
//   - "editor/captions" (Auto captions, wave 68): Dart extracts a
//     clip window's audio to a WAV file and asks here to have
//     Android's ON-DEVICE speech recogniser listen to that file
//     (never the microphone, never an upload), answering with the
//     heard words and — when the recogniser reports them — each
//     word's start time (see lib/engine/caption_recognizer.dart).
//   - "editor/clipper" (PlayCut extraction, download fix #2):
//     Dart hands over a YouTube video id and asks here to run
//     NewPipeExtractor on it, answering with the video's facts
//     and its offered streams as plain maps — the URLs Dart's
//     own ranged downloader then pours (see ClipperExtractor.kt
//     and lib/clipper/youtube_clipper_source.dart).
//   - "editor/cutout" (Person Cutout, wave 73): Dart hands
//     over one still frame's path and asks here to read the
//     person in it with ML Kit's on-device selfie
//     segmentation (never an upload), answering with a mask
//     PNG written to the asked path plus the share of the
//     frame the person covers (see PersonSegmenter.kt and
//     lib/engine/person_segmenter.dart).
//   - "editor/faces" (Direct Clips, wave 80): Dart hands
//     over one still frame's path and asks here to read the
//     largest face in it with ML Kit's on-device face
//     detection (never an upload), answering with the
//     face's box as fractions of the frame (see
//     FaceFinder.kt and lib/engine/face_finder.dart).

package com.sal.editor

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognitionPart
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    // --- Auto captions ("editor/captions") state -----------------
    // One listening at a time: the recogniser in flight, the Dart
    // result it will answer, and the two things to release when it
    // finishes — the file descriptor handed to the recogniser (the
    // caller owns closing it, per the audio-source contract) and
    // the temporary raw-PCM file behind that descriptor.
    private var captionRecognizer: SpeechRecognizer? = null
    private var captionResult: MethodChannel.Result? = null
    private var captionPfd: ParcelFileDescriptor? = null
    private var captionPcmFile: File? = null

    // Wires up the platform channels as soon as the Flutter engine
    // exists, and routes each Dart call to its handler below.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The channel name must match lut_store.dart exactly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The app's private files folder (Context.getFilesDir):
                    // it survives until the app is removed, unlike the
                    // cache folders — imported LUT files are copied
                    // under it so a saved project never points at a
                    // cache path that can vanish.
                    "filesDirPath" -> result.success(filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }
        // The channel name must match app_installer.dart exactly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/installer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Open the system installer for a downloaded APK.
                    "installApk" -> installApk(call.argument<String>("path"), result)
                    // The app's REAL cache folder — the one <cache-path>
                    // in res/xml/file_paths.xml covers. Dart's
                    // Directory.systemTemp is code_cache on Android,
                    // which the FileProvider does NOT cover, so the
                    // downloaded APK must be saved HERE for installApk's
                    // FileProvider URI to work (v2.0.1 fix).
                    "cacheDirPath" -> result.success(cacheDir.absolutePath)
                    // Is this app currently allowed to install APKs?
                    "canInstall" -> result.success(canRequestInstalls())
                    // Open the settings page for that permission.
                    "openInstallSettings" -> result.success(openInstallSettings())
                    else -> result.notImplemented()
                }
            }
        // The channel name must match media_saver.dart exactly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Save a finished export into the phone's Gallery.
                    "saveToGallery" -> saveToGallery(
                        call.argument<String>("path"),
                        call.argument<String>("name"),
                        result
                    )
                    // Save a finished photo into the phone's Gallery.
                    "saveImageToGallery" -> saveImageToGallery(
                        call.argument<String>("path"),
                        call.argument<String>("name"),
                        result
                    )
                    // Save an audio-only export into the phone's
                    // Music library (Music/Editor album).
                    "saveAudioToGallery" -> saveAudioToGallery(
                        call.argument<String>("path"),
                        call.argument<String>("name"),
                        result
                    )
                    // Open the share chooser for a finished export.
                    "shareVideo" -> shareVideo(call.argument<String>("path"), result)
                    // Open the share chooser for a finished photo.
                    "shareImage" -> shareImage(call.argument<String>("path"), result)
                    // Open the share chooser for any other file (the
                    // "Download my data" export).
                    "shareFile" -> shareFile(call.argument<String>("path"), result)
                    // Is one named app (today: a TikTok build)
                    // installed on this phone?
                    "isPackageInstalled" -> result.success(
                        isPackageInstalled(call.argument<String>("package"))
                    )
                    // Hand a video straight to one named app (the
                    // TikTok posting screen), with no chooser.
                    "shareVideoToPackage" -> shareVideoToPackage(
                        call.argument<String>("path"),
                        call.argument<String>("package"),
                        result
                    )
                    // Does one of our albums already hold a file
                    // with this name? (The export flows probe
                    // before saving, so a chosen name is
                    // uniquified instead of overwritten.)
                    "galleryNameExists" -> result.success(
                        galleryNameExists(
                            call.argument<String>("kind"),
                            call.argument<String>("name")
                        )
                    )
                    else -> result.notImplemented()
                }
            }
        // The channel name must match caption_recognizer.dart exactly.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/captions")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Listen to one extracted WAV chunk on the
                    // device and answer with what was heard.
                    "recognize" -> recognizeCaptions(
                        call.argument<String>("path"),
                        call.argument<String>("language"),
                        call.argument<Int>("durationMs") ?: 0,
                        result
                    )
                    // Stop the listening in flight: the pending
                    // "recognize" answers with the 'cancelled'
                    // error, and this call itself just confirms.
                    "cancel" -> {
                        cancelCaptions()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // The channel name must match youtube_clipper_source.dart
        // exactly. The work itself lives in ClipperExtractor.kt:
        // extraction is network work, so it runs on that
        // object's background lane and answers when it lands.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/clipper")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Extract one video's facts and offered
                    // streams (see ClipperExtractor.kt for the
                    // payload shape and the error codes).
                    "extract" -> ClipperExtractor.extract(
                        call.argument<String>("videoId"),
                        result
                    )
                    else -> result.notImplemented()
                }
            }
        // The channel name must match person_segmenter.dart
        // exactly. The work itself lives in
        // PersonSegmenter.kt: the model run is phone work,
        // so it runs on that object's background lane and
        // answers when it lands.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/cutout")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Read one frame's person mask (see
                    // PersonSegmenter.kt for the payload
                    // shape and the error codes).
                    "segment" -> PersonSegmenter.segment(
                        call.argument<String>("imagePath"),
                        call.argument<String>("maskPath"),
                        result
                    )
                    else -> result.notImplemented()
                }
            }
        // The channel name must match face_finder.dart
        // exactly. The work itself lives in FaceFinder.kt:
        // the model run is phone work, so it runs on that
        // object's background lane and answers when it
        // lands.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "editor/faces")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Read one frame's largest face box (see
                    // FaceFinder.kt for the payload shape
                    // and the error codes).
                    "findFace" -> FaceFinder.findFace(
                        call.argument<String>("imagePath"),
                        result
                    )
                    else -> result.notImplemented()
                }
            }
    }

    // If the activity itself goes away mid-listen, the pending
    // Dart ask must still be answered — an unanswered channel
    // call would leave the sheet spinning forever.
    override fun onDestroy() {
        // A pending listen is failed with its real reason.
        if (captionResult != null) {
            finishCaptionError(
                "recognizerFailed",
                "The app was closed while listening."
            )
        }
        super.onDestroy()
    }

    // True when Android allows this app to install APK files.
    // The per-app permission exists only on Android 8 (API 26) and
    // newer; older versions allow installs without it.
    private fun canRequestInstalls(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    // Opens the system settings page where the user can allow this app
    // to install other apps. Returns false on Android below 8, where
    // that page does not exist (and is never needed).
    private fun openInstallSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        // The "package:" URI points the settings page at THIS app.
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:$packageName")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
        return true
    }

    // The install flow:
    //   - no path / file missing -> error carrying the real problem
    //   - installs not allowed   -> open the settings page instead and
    //                               answer "needs_permission", so Dart
    //                               can tell the user what to do
    //   - otherwise              -> open the system installer and
    //                               answer "started"
    private fun installApk(path: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the path of the downloaded file.
            if (path.isNullOrEmpty()) {
                result.error("NO_PATH", "No APK file path was given", null)
                return
            }
            // The downloaded file must actually be there.
            val file = File(path)
            if (!file.exists()) {
                result.error("FILE_MISSING", "Downloaded file not found: $path", null)
                return
            }
            // Android 8+: without the user's permission this app may
            // not install anything — send them to settings first.
            if (!canRequestInstalls()) {
                openInstallSettings()
                result.success("needs_permission")
                return
            }
            // A content:// URI from our FileProvider lets the installer
            // read the file even though it sits in our private cache.
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            // ACTION_VIEW with the APK mime type IS the system installer.
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            result.success("started")
        } catch (e: Exception) {
            // Whatever really went wrong is reported, never hidden
            // behind a generic message (LESSONS.md rule 3).
            result.error("INSTALL_FAILED", e.message ?: e.toString(), null)
        }
    }

    // Saves the exported video at [srcPath] into the phone's Gallery
    // under [displayName], inside a "Movies/Editor" album, and answers
    // with a human location for the saved copy.
    //
    // Two Android generations need two routes:
    //   - API 29+ (Android 10+): insert through MediaStore — no storage
    //     permission needed for the app's own album.
    //   - API 24-28: copy into the public Movies folder (needs
    //     WRITE_EXTERNAL_STORAGE, declared maxSdkVersion 28 in the
    //     manifest) and tell the media scanner, so the Gallery app
    //     picks the file up.
    // Every failure answers with the real problem (LESSONS.md rule 3).
    private fun saveToGallery(srcPath: String?, displayName: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the exported file and its new name.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No video file path was given", null)
                return
            }
            if (displayName.isNullOrEmpty()) {
                result.error("NO_NAME", "No file name was given for the video", null)
                return
            }
            // The exported file must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Video file not found: $srcPath", null)
                return
            }
            // Pick the route for this Android version and do the save.
            val location = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveToGalleryMediaStore(source, displayName)
            } else {
                saveToGalleryLegacy(source, displayName)
            }
            result.success(location)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // API 29+ route: a MediaStore insert into the Movies/Editor album.
    // The entry is created as IS_PENDING (invisible) while the bytes are
    // copied, then published by clearing the flag — so the Gallery never
    // shows a half-written video. Returns "Movies/Editor/<displayName>".
    private fun saveToGalleryMediaStore(source: File, displayName: String): String {
        // The new Gallery entry: name, type, album, still pending.
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/Editor")
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        // Insert the entry; the resolver hands back its content URI.
        val uri = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("The Gallery refused the new video entry")
        try {
            // Stream-copy the exported bytes into the Gallery entry.
            val output = contentResolver.openOutputStream(uri)
                ?: throw IllegalStateException("Could not open the Gallery entry for writing")
            output.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            }
            // All bytes are in: publish the entry to the Gallery.
            val publish = ContentValues().apply {
                put(MediaStore.Video.Media.IS_PENDING, 0)
            }
            contentResolver.update(uri, publish, null, null)
        } catch (e: Exception) {
            // Never leave a broken pending entry behind in the Gallery.
            contentResolver.delete(uri, null, null)
            throw e
        }
        // The human location Dart shows/logs for the saved video.
        return "Movies/Editor/$displayName"
    }

    // API 24-28 route: a plain file copy into the public Movies/Editor
    // folder, then a media scan so the Gallery app sees it. Returns the
    // public file's full path.
    private fun saveToGalleryLegacy(source: File, displayName: String): String {
        // The public Movies folder, with our own "Editor" album inside.
        val moviesDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES)
        val albumDir = File(moviesDir, "Editor")
        // Create the album folder on first use.
        if (!albumDir.exists()) albumDir.mkdirs()
        if (!albumDir.exists()) {
            throw IllegalStateException("Could not create the folder: ${albumDir.absolutePath}")
        }
        // The destination file inside the album.
        val target = File(albumDir, displayName)
        // Stream-copy the exported bytes into the public folder.
        target.outputStream().use { out ->
            source.inputStream().use { input -> input.copyTo(out) }
        }
        // Tell the media scanner about the new file right away, so it
        // appears in the Gallery without waiting for a rescan/reboot.
        MediaScannerConnection.scanFile(
            this,
            arrayOf(target.absolutePath),
            arrayOf("video/mp4"),
            null
        )
        // The human location Dart shows/logs for the saved video.
        return target.absolutePath
    }

    // Saves the finished photo at [srcPath] into the phone's Gallery
    // under [displayName], inside a "Pictures/Editor" album, and
    // answers with a human location for the saved copy. This is
    // saveToGallery mirrored for pictures: same two routes (a
    // MediaStore insert on API 29+, a public-folder copy + media
    // scan on API 24-28), with the Images collection, the image
    // type read from the name (see imageMimeType) and the
    // Pictures folder in place of their video twins.
    // Every failure answers with the real problem (LESSONS.md rule 3).
    private fun saveImageToGallery(srcPath: String?, displayName: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the finished photo and its new name.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No photo file path was given", null)
                return
            }
            if (displayName.isNullOrEmpty()) {
                result.error("NO_NAME", "No file name was given for the photo", null)
                return
            }
            // The finished photo must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Photo file not found: $srcPath", null)
                return
            }
            // Pick the route for this Android version and do the save.
            val location = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveImageToGalleryMediaStore(source, displayName)
            } else {
                saveImageToGalleryLegacy(source, displayName)
            }
            result.success(location)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // The MIME type an image save is filed under, read from the
    // display name the Dart side chose: a ".gif" name is a GIF
    // export (the Export panel's "Export as GIF"), a ".png" name
    // is a photo saved in the PNG format (the photo editor's Size
    // panel choice), and everything else is a finished photo and
    // stays JPEG, exactly as before. Filing a GIF as JPEG would
    // make the Gallery show a still first frame (or refuse the
    // entry) instead of the animation; filing a PNG as JPEG would
    // mislabel a lossless file the same way.
    private fun imageMimeType(displayName: String): String {
        return when {
            displayName.endsWith(".gif", ignoreCase = true) -> "image/gif"
            displayName.endsWith(".png", ignoreCase = true) -> "image/png"
            else -> "image/jpeg"
        }
    }

    // API 29+ route: a MediaStore insert into the Pictures/Editor
    // album. The entry is created as IS_PENDING (invisible) while
    // the bytes are copied, then published by clearing the flag —
    // so the Gallery never shows a half-written photo. Returns
    // "Pictures/Editor/<displayName>".
    private fun saveImageToGalleryMediaStore(source: File, displayName: String): String {
        // The new Gallery entry: name, type, album, still pending.
        // The type follows the name (see imageMimeType): JPEG for a
        // photo, GIF for a GIF export.
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Images.Media.MIME_TYPE, imageMimeType(displayName))
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Editor")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        // Insert the entry; the resolver hands back its content URI.
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("The Gallery refused the new photo entry")
        try {
            // Stream-copy the finished bytes into the Gallery entry.
            val output = contentResolver.openOutputStream(uri)
                ?: throw IllegalStateException("Could not open the Gallery entry for writing")
            output.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            }
            // All bytes are in: publish the entry to the Gallery.
            val publish = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            contentResolver.update(uri, publish, null, null)
        } catch (e: Exception) {
            // Never leave a broken pending entry behind in the Gallery.
            contentResolver.delete(uri, null, null)
            throw e
        }
        // The human location Dart shows/logs for the saved photo.
        return "Pictures/Editor/$displayName"
    }

    // API 24-28 route: a plain file copy into the public
    // Pictures/Editor folder, then a media scan so the Gallery app
    // sees it. Returns the public file's full path.
    private fun saveImageToGalleryLegacy(source: File, displayName: String): String {
        // The public Pictures folder, with our own "Editor" album inside.
        val picturesDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
        val albumDir = File(picturesDir, "Editor")
        // Create the album folder on first use.
        if (!albumDir.exists()) albumDir.mkdirs()
        if (!albumDir.exists()) {
            throw IllegalStateException("Could not create the folder: ${albumDir.absolutePath}")
        }
        // The destination file inside the album.
        val target = File(albumDir, displayName)
        // Stream-copy the finished bytes into the public folder.
        target.outputStream().use { out ->
            source.inputStream().use { input -> input.copyTo(out) }
        }
        // Tell the media scanner about the new file right away, so it
        // appears in the Gallery without waiting for a rescan/reboot.
        // The scanned type follows the name, like the MediaStore
        // route (see imageMimeType).
        MediaScannerConnection.scanFile(
            this,
            arrayOf(target.absolutePath),
            arrayOf(imageMimeType(displayName)),
            null
        )
        // The human location Dart shows/logs for the saved photo.
        return target.absolutePath
    }

    // Saves the audio-only export at [srcPath] into the phone's
    // Music library under [displayName], inside a "Music/Editor"
    // album, and answers with a human location for the saved copy.
    // This is saveToGallery mirrored for sound: same two routes (a
    // MediaStore insert on API 29+, a public-folder copy + media
    // scan on API 24-28), with the Audio collection, the M4A type
    // ("audio/mp4") and the Music folder in place of their video
    // twins — so the file lands where the user's music apps look.
    // Every failure answers with the real problem (LESSONS.md rule 3).
    private fun saveAudioToGallery(srcPath: String?, displayName: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the exported file and its new name.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No audio file path was given", null)
                return
            }
            if (displayName.isNullOrEmpty()) {
                result.error("NO_NAME", "No file name was given for the audio", null)
                return
            }
            // The exported file must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Audio file not found: $srcPath", null)
                return
            }
            // Pick the route for this Android version and do the save.
            val location = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveAudioToGalleryMediaStore(source, displayName)
            } else {
                saveAudioToGalleryLegacy(source, displayName)
            }
            result.success(location)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // API 29+ route: a MediaStore insert into the Music/Editor
    // album. The entry is created as IS_PENDING (invisible) while
    // the bytes are copied, then published by clearing the flag —
    // so no music app ever sees a half-written file. Returns
    // "Music/Editor/<displayName>".
    private fun saveAudioToGalleryMediaStore(source: File, displayName: String): String {
        // The new Music entry: name, type, album, still pending.
        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
            put(MediaStore.Audio.Media.RELATIVE_PATH, "Music/Editor")
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        // Insert the entry; the resolver hands back its content URI.
        val uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("The Music library refused the new audio entry")
        try {
            // Stream-copy the exported bytes into the Music entry.
            val output = contentResolver.openOutputStream(uri)
                ?: throw IllegalStateException("Could not open the Music entry for writing")
            output.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            }
            // All bytes are in: publish the entry to the library.
            val publish = ContentValues().apply {
                put(MediaStore.Audio.Media.IS_PENDING, 0)
            }
            contentResolver.update(uri, publish, null, null)
        } catch (e: Exception) {
            // Never leave a broken pending entry behind in the library.
            contentResolver.delete(uri, null, null)
            throw e
        }
        // The human location Dart shows/logs for the saved audio.
        return "Music/Editor/$displayName"
    }

    // API 24-28 route: a plain file copy into the public
    // Music/Editor folder, then a media scan so music apps see it.
    // Returns the public file's full path.
    private fun saveAudioToGalleryLegacy(source: File, displayName: String): String {
        // The public Music folder, with our own "Editor" album inside.
        val musicDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
        val albumDir = File(musicDir, "Editor")
        // Create the album folder on first use.
        if (!albumDir.exists()) albumDir.mkdirs()
        if (!albumDir.exists()) {
            throw IllegalStateException("Could not create the folder: ${albumDir.absolutePath}")
        }
        // The destination file inside the album.
        val target = File(albumDir, displayName)
        // Stream-copy the exported bytes into the public folder.
        target.outputStream().use { out ->
            source.inputStream().use { input -> input.copyTo(out) }
        }
        // Tell the media scanner about the new file right away, so it
        // appears in music apps without waiting for a rescan/reboot.
        MediaScannerConnection.scanFile(
            this,
            arrayOf(target.absolutePath),
            arrayOf("audio/mp4"),
            null
        )
        // The human location Dart shows/logs for the saved audio.
        return target.absolutePath
    }

    // Answers whether the album for [kind] already holds a file
    // named [displayName]: "video" is Movies/Editor, "image" is
    // Pictures/Editor, "audio" is Music/Editor — the same albums
    // the save routes above write into. Dart probes with this
    // before a save (see MediaSaver.galleryNameExists), so a
    // name the user chose can be uniquified ("My Video 2.mp4")
    // instead of landing on top of the file already there —
    // the legacy save route is a plain copy and WOULD overwrite.
    //
    // A probe is a question, not a delivery: anything that goes
    // wrong while asking (an unknown kind, a refused query)
    // answers FALSE ("not there"), and the save that follows
    // proceeds as it always has and reports its own outcome.
    private fun galleryNameExists(kind: String?, displayName: String?): Boolean {
        // Both halves of the question must be present.
        if (kind.isNullOrEmpty() || displayName.isNullOrEmpty()) return false
        return try {
            // The public folder and the MediaStore collection
            // for this kind (the save routes' own two homes).
            val (publicDir, collection) = when (kind) {
                "video" -> Environment.DIRECTORY_MOVIES to
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                "image" -> Environment.DIRECTORY_PICTURES to
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                "audio" -> Environment.DIRECTORY_MUSIC to
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                // An unknown kind has no album to ask about.
                else -> return false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // MediaStore route: an entry with this exact
                // name in this exact album (the relative path
                // every save above writes).
                val albumPath = "$publicDir/Editor"
                val cursor = contentResolver.query(
                    collection,
                    arrayOf(MediaStore.MediaColumns._ID),
                    "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                        "${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                    arrayOf(displayName, "$albumPath/"),
                    null
                )
                // The cursor's count is the answer; some
                // providers spell the stored relative path
                // without the trailing slash, so a miss falls
                // through to the no-slash spelling before
                // answering "not there".
                val found = cursor?.use { it.count > 0 } ?: false
                if (found) {
                    true
                } else {
                    val retry = contentResolver.query(
                        collection,
                        arrayOf(MediaStore.MediaColumns._ID),
                        "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                            "${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                        arrayOf(displayName, albumPath),
                        null
                    )
                    retry?.use { it.count > 0 } ?: false
                }
            } else {
                // Legacy route: the file itself, in the public
                // folder's Editor album (the copy route's home).
                val albumDir = File(
                    Environment.getExternalStoragePublicDirectory(publicDir),
                    "Editor"
                )
                File(albumDir, displayName).exists()
            }
        } catch (e: Exception) {
            // A probe never fails the export (see the header).
            false
        }
    }

    // Opens Android's share chooser for the exported video at [srcPath]
    // (WhatsApp, Facebook, ... — wherever the user wants to send it).
    //
    // Other apps cannot read our private temp folder, so the file is
    // first copied into the app cache and handed out as a content://
    // URI through the same FileProvider the installer uses (cache-path
    // is already in res/xml/file_paths.xml).
    private fun shareVideo(srcPath: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the exported file.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No video file path was given", null)
                return
            }
            // The exported file must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Video file not found: $srcPath", null)
                return
            }
            // The shareable copy in the cache, clearly named as a share.
            val shareFile = File(cacheDir, "share_${source.name}")
            // Copy only when the source is not already that very file
            // (copying a file onto itself would corrupt it).
            if (shareFile.absolutePath != source.absolutePath) {
                shareFile.outputStream().use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                }
            }
            // A content:// URI other apps may read (with our grant).
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareFile)
            // ACTION_SEND with the video attached IS the share sheet's
            // data; the chooser lets the user pick the receiving app.
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "video/mp4"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            // Wrap in a chooser titled "Share video" and show it.
            val chooser = Intent.createChooser(sendIntent, "Share video")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            result.success(null)
        } catch (e: Exception) {
            // The real reason, never a generic message (rule 3).
            result.error("SHARE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // Opens Android's share chooser for the finished photo at
    // [srcPath] — shareVideo mirrored for pictures: the file is
    // first copied into the app cache and handed out as a
    // content:// URI through the same FileProvider, with the JPEG
    // type instead of the video type.
    private fun shareImage(srcPath: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the finished photo.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No photo file path was given", null)
                return
            }
            // The finished photo must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Photo file not found: $srcPath", null)
                return
            }
            // The shareable copy in the cache, clearly named as a share.
            val shareFile = File(cacheDir, "share_${source.name}")
            // Copy only when the source is not already that very file
            // (copying a file onto itself would corrupt it).
            if (shareFile.absolutePath != source.absolutePath) {
                shareFile.outputStream().use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                }
            }
            // A content:// URI other apps may read (with our grant).
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareFile)
            // ACTION_SEND with the photo attached IS the share sheet's
            // data; the chooser lets the user pick the receiving app.
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "image/jpeg"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            // Wrap in a chooser titled "Share photo" and show it.
            val chooser = Intent.createChooser(sendIntent, "Share photo")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            result.success(null)
        } catch (e: Exception) {
            // The real reason, never a generic message (rule 3).
            result.error("SHARE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // Opens the share chooser for ANY file (today: the "Download my
    // data" JSON export from Settings). Same route as shareVideo —
    // copy into the app cache, hand out a content:// URI through the
    // same FileProvider — but the intent's type follows the file
    // instead of claiming everything is a video.
    private fun shareFile(srcPath: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the file.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No file path was given", null)
                return
            }
            // The file must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "File not found: $srcPath", null)
                return
            }
            // The shareable copy in the cache, clearly named as a share.
            val shareFile = File(cacheDir, "share_${source.name}")
            // Copy only when the source is not already that very file
            // (copying a file onto itself would corrupt it).
            if (shareFile.absolutePath != source.absolutePath) {
                shareFile.outputStream().use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                }
            }
            // A content:// URI other apps may read (with our grant).
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareFile)
            // The type follows the file: JSON data reads as JSON,
            // text as text, anything else as a generic file — never
            // as a video it is not.
            val type = when (source.extension.lowercase()) {
                "json" -> "application/json"
                "txt" -> "text/plain"
                else -> "*/*"
            }
            // ACTION_SEND with the file attached IS the share sheet's
            // data; the chooser lets the user pick the receiving app.
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                this.type = type
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            // Wrap in a chooser titled "Share file" and show it.
            val chooser = Intent.createChooser(sendIntent, "Share file")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            result.success(null)
        } catch (e: Exception) {
            // The real reason, never a generic message (rule 3).
            result.error("SHARE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // True when the app named by [packageName] is installed on this
    // phone. The "Post to TikTok" flow asks this about each TikTok
    // build in turn (the Dart side owns the id list and the order).
    //
    // Android 11 (API 30) and newer hide other apps from queries
    // unless they are declared in the manifest's <queries> block —
    // both TikTok builds are declared there, or this would answer
    // false even on phones where TikTok is installed.
    private fun isPackageInstalled(packageName: String?): Boolean {
        // No name, no answer — treat as not installed.
        if (packageName.isNullOrEmpty()) return false
        return try {
            // Throws NameNotFoundException when the app is absent
            // (or not visible to us — see the <queries> note above).
            packageManager.getPackageInfo(packageName, 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
    }

    // Hands the exported video at [srcPath] DIRECTLY to the app
    // named by [packageName] (the "Post to TikTok" flow): an
    // ACTION_SEND intent aimed at that one package, with NO chooser,
    // so the user lands on TikTok's own posting screen with the
    // video attached and finishes the post there. This app never
    // posts anything itself.
    //
    // Answers true when the target app was opened. Answers false —
    // not an error — when the app cannot be opened after all (it was
    // uninstalled between the installed-check and this call, or none
    // of its screens accepts a video): Dart then falls back to the
    // ordinary share chooser. Real problems (no path, missing file)
    // answer with an error carrying the real reason (rule 3), the
    // same contract shareVideo keeps.
    private fun shareVideoToPackage(srcPath: String?, packageName: String?, result: MethodChannel.Result) {
        try {
            // Dart must hand over the exported file and the target.
            if (srcPath.isNullOrEmpty()) {
                result.error("NO_PATH", "No video file path was given", null)
                return
            }
            if (packageName.isNullOrEmpty()) {
                result.error("NO_PACKAGE", "No target app package was given", null)
                return
            }
            // The exported file must actually be there.
            val source = File(srcPath)
            if (!source.exists()) {
                result.error("FILE_MISSING", "Video file not found: $srcPath", null)
                return
            }
            // The shareable copy in the cache, clearly named as a
            // share (same route as shareVideo: other apps cannot
            // read our private temp folder).
            val shareFile = File(cacheDir, "share_${source.name}")
            // Copy only when the source is not already that very
            // file (copying a file onto itself would corrupt it).
            if (shareFile.absolutePath != source.absolutePath) {
                shareFile.outputStream().use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                }
            }
            // A content:// URI the target app may read (with our
            // grant), through the same FileProvider as every share.
            // The authority is built from THIS app's package (the
            // explicit this.packageName — the plain name here is the
            // target app's, which would name a provider we do not own).
            val uri = FileProvider.getUriForFile(this, "${this.packageName}.fileprovider", shareFile)
            // The send intent, aimed at the one named app: setting
            // the package is what skips the chooser and lands the
            // user on that app's own posting screen.
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "video/mp4"
                putExtra(Intent.EXTRA_STREAM, uri)
                setPackage(packageName)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            // Grant the read permission to that app explicitly too,
            // so it can open the video even if it reads the grant
            // lazily after the intent arrives.
            grantUriPermission(
                packageName,
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            try {
                // Open the target app with the video attached.
                startActivity(sendIntent)
                result.success(true)
            } catch (e: ActivityNotFoundException) {
                // The app is gone or has no screen for a video:
                // "could not start" is a normal answer here, not a
                // failure — Dart falls back to the share chooser.
                result.success(false)
            }
        } catch (e: Exception) {
            // The real reason, never a generic message (rule 3).
            result.error("SHARE_FAILED", e.message ?: e.toString(), null)
        }
    }

    // --- Auto captions ("editor/captions") -----------------------
    //
    // The flow for one chunk, in order — every refusal is a NAMED
    // error whose code the Dart side turns into plain English
    // (captionChannelErrorMessage in caption_recognizer.dart):
    //   1. one listening at a time ('busy');
    //   2. the WAV file must be there ('audioFailed');
    //   3. a recognition service must exist ('noService');
    //   4. an ON-DEVICE recogniser must exist ('noOnDevice') —
    //      the feature's promise is that nothing is uploaded, so
    //      the plain (possibly online) recogniser is never used,
    //      and a recogniser that would silently fall back to the
    //      microphone is never fed a file;
    //   5. the microphone permission must be held ('noPermission')
    //      — SpeechRecognizer's documented contract, asked for
    //      here when missing so the NEXT tap can proceed;
    //   6. on Android 13+, the language must already be ON the
    //      phone for on-device listening
    //      ('languageNotDownloaded' / 'languageNotSupported') —
    //      this app NEVER downloads a language pack
    //      (SpeechRecognizer.triggerModelDownload is deliberately
    //      not called, anywhere);
    //   7. only then does the listening start, fed from the file.

    // The request code for the microphone permission ask below.
    private companion object {
        const val CAPTION_PERMISSION_REQUEST = 6801
    }

    // Listens to the WAV chunk at [path] in [language] (a BCP-47
    // tag) and answers [result] with the heard segment — a map
    // {text, startMs, endMs, words} whose words are
    // [{word, startMs, endMs}] when the recogniser reported word
    // timings and null when it did not — or with null when the
    // chunk held no recognised speech (a music-only chunk is a
    // normal answer; the Dart side names the failure only when
    // EVERY chunk comes back empty). [durationMs] is the chunk's
    // length: the last word's end and the segment's end are read
    // against it, because the recogniser's parts carry word
    // STARTS only.
    private fun recognizeCaptions(
        path: String?,
        language: String?,
        durationMs: Int,
        result: MethodChannel.Result
    ) {
        // (1) One listening at a time: the channel's state below
        // is built for a single flight.
        if (captionResult != null) {
            result.error(
                "busy",
                "A listening is already running.",
                null
            )
            return
        }
        // (2) Dart must hand over the chunk's file, and it must
        // actually be there.
        if (path.isNullOrEmpty()) {
            result.error("audioFailed", "No audio file path was given", null)
            return
        }
        val wavFile = File(path)
        if (!wavFile.exists()) {
            result.error(
                "audioFailed",
                "Audio file not found: $path",
                null
            )
            return
        }
        // The language tag is required — listening "in some
        // language" is exactly what the honest-language rule
        // forbids.
        if (language.isNullOrEmpty()) {
            result.error(
                "languageNotSupported",
                "No language was chosen for the listening.",
                null
            )
            return
        }
        try {
            // (3) A recognition service must exist on this phone.
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                result.error(
                    "noService",
                    "This phone has no speech recognition service.",
                    null
                )
                return
            }
            // (4) An on-device recogniser must exist (Android 12 /
            // API 31 brought it): without one, listening would
            // leave the phone, which this feature never does.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
            ) {
                result.error(
                    "noOnDevice",
                    "This phone has no on-device speech recogniser.",
                    null
                )
                return
            }
            // (5) The recogniser's permission: asked for when
            // missing, and named when refused — the user allows
            // it on Android's own dialog, then taps Start again.
            if (ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.RECORD_AUDIO),
                    CAPTION_PERMISSION_REQUEST
                )
                result.error(
                    "noPermission",
                    "Microphone permission is needed for on-device " +
                        "captions.",
                    null
                )
                return
            }
        } catch (e: Exception) {
            // Whatever really went wrong is reported, never hidden
            // behind a generic message (LESSONS.md rule 3).
            result.error("recognizerFailed", e.message ?: e.toString(), null)
            return
        }
        // The recogniser: the on-device one (see step 4). Built
        // BEFORE the flight goes live, so a failure here still
        // answers this call directly.
        val recognizer = try {
            SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        } catch (e: Exception) {
            result.error(
                "recognizerFailed",
                e.message ?: e.toString(),
                null
            )
            return
        }
        captionRecognizer = recognizer
        // From here the flight is live: this call's result is the
        // one the listener (or a cancel) will answer.
        captionResult = result
        // (6) The language check (Android 13 / API 33 brought
        // checkRecognitionSupport), then the listening itself —
        // startCaptionListening runs in both branches: directly
        // on older Android, from the support callback on 13+.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            checkCaptionLanguageThenListen(
                recognizer,
                wavFile,
                language,
                durationMs
            )
        } else {
            startCaptionListening(recognizer, wavFile, language, durationMs)
        }
    }

    // Step 6 (Android 13+): asks the recogniser which languages
    // it can hear ON THE DEVICE, and starts the listening only
    // when [language] is already installed for it. A language
    // that is supported but not installed is the named
    // 'languageNotDownloaded' failure — this app never downloads
    // the pack. A support check that itself fails, or reports
    // nothing either way, does not block the listening: the
    // listener's own error then names the problem if there is
    // one.
    private fun checkCaptionLanguageThenListen(
        recognizer: SpeechRecognizer,
        wavFile: File,
        language: String,
        durationMs: Int
    ) {
        // The check's intent: the language is the question — the
        // audio source plays no part in the answer.
        val checkIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
            )
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        try {
            recognizer.checkRecognitionSupport(
                checkIntent,
                mainExecutor,
                object : RecognitionSupportCallback {
                    override fun onSupportResult(support: RecognitionSupport) {
                        // The language's own part ('ur' of 'ur-PK'):
                        // packs are filed by language, and a
                        // regional tag is served by its language's
                        // pack.
                        val wanted = language.substringBefore('-')
                        // True when a language list holds the
                        // wanted language (exactly, or by its own
                        // language part).
                        fun holds(list: List<String>): Boolean =
                            list.any {
                                it == language ||
                                    it.substringBefore('-') == wanted
                            }
                        when {
                            // Already on the phone: listen.
                            holds(support.installedOnDeviceLanguages) ->
                                startCaptionListening(
                                    recognizer, wavFile, language, durationMs
                                )
                            // Known to the phone but not downloaded:
                            // named — never downloaded by this app.
                            holds(support.supportedOnDeviceLanguages) ||
                                holds(support.pendingOnDeviceLanguages) ->
                                finishCaptionError(
                                    "languageNotDownloaded",
                                    "The language is not downloaded on " +
                                        "this phone."
                                )
                            // The phone reported lists and the
                            // language is in none of them — but ONLY
                            // refuse when the lists say anything at
                            // all: a service that reports nothing has
                            // not said the language is unsupported,
                            // so the listening itself decides.
                            support.supportedOnDeviceLanguages.isNotEmpty() ||
                                support.installedOnDeviceLanguages
                                    .isNotEmpty() ->
                                finishCaptionError(
                                    "languageNotSupported",
                                    "The language is not supported by " +
                                        "this phone's speech listener."
                                )
                            // Nothing reported either way: listen
                            // and let the listener answer.
                            else -> startCaptionListening(
                                recognizer, wavFile, language, durationMs
                            )
                        }
                    }

                    override fun onError(error: Int) {
                        // The check itself failed: the listening is
                        // the honest next step (its own errors are
                        // named below).
                        startCaptionListening(
                            recognizer, wavFile, language, durationMs
                        )
                    }
                }
            )
        } catch (e: Exception) {
            // A check that throws must not strand the flight: the
            // pending result is answered with the real reason.
            finishCaptionError(
                "recognizerFailed",
                e.message ?: e.toString()
            )
        }
    }

    // Step 7: feeds [wavFile] to [recognizer] and wires the
    // listener that answers the pending Dart result. The file is
    // handed over through the audio-source extra: a file
    // descriptor over the WAV's PCM payload (see
    // captionPcmPayload), plus the format extras that describe
    // it — 16 kHz, 16-bit PCM, one channel, exactly what the
    // Dart side extracted (caption_recognizer.dart's sampleRate).
    private fun startCaptionListening(
        recognizer: SpeechRecognizer,
        wavFile: File,
        language: String,
        durationMs: Int
    ) {
        // A cancel that landed during the language check leaves
        // no flight to start (its result is already answered).
        if (captionResult == null) return
        try {
            // The WAV's PCM payload as its own file, so the
            // descriptor below reads speech from its first byte
            // (a WAV header read as samples would be a click of
            // noise at the head of the chunk).
            val pcmFile = captionPcmPayload(wavFile)
            captionPcmFile = pcmFile
            // The descriptor the recogniser reads. This side owns
            // closing it (the audio-source contract), which
            // cleanupCaptions does when the flight ends.
            val pfd = ParcelFileDescriptor.open(
                pcmFile,
                ParcelFileDescriptor.MODE_READ_ONLY
            )
            captionPfd = pfd
            // The listening intent: free-form speech in exactly
            // the chosen language, offline preferred (the
            // recogniser is the on-device one regardless), word
            // timings requested, one best answer.
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                .putExtra(RecognizerIntent.EXTRA_REQUEST_WORD_TIMING, true)
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pfd)
                .putExtra(
                    RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE,
                    16000
                )
                .putExtra(
                    RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            // The listener that answers the pending result.
            recognizer.setRecognitionListener(
                captionListener(durationMs)
            )
            // Listen. (SpeechRecognizer lives on the main thread;
            // channel calls arrive there already.)
            recognizer.startListening(intent)
        } catch (e: Exception) {
            // The real reason, named (rule 3).
            finishCaptionError(
                "recognizerFailed",
                e.message ?: e.toString()
            )
        }
    }

    // The listener for one chunk's listening: onResults builds
    // the segment the Dart side parses (see
    // parseCaptionChunkResult in caption_recognizer.dart);
    // onError maps the recogniser's error codes onto the
    // channel's named failures — except "no match" and "speech
    // timeout", which for a FILE chunk mean the chunk held no
    // usable speech and answer as an empty result, not a
    // failure.
    private fun captionListener(durationMs: Int): RecognitionListener {
        return object : RecognitionListener {
            // The flight is ready to hear the file: nothing to
            // report (the Dart side shows its own progress).
            override fun onReadyForSpeech(params: Bundle?) {}

            // Speech has begun in the file: nothing to report.
            override fun onBeginningOfSpeech() {}

            // The input level moved: not reported (this is a
            // file, not a live microphone needle).
            override fun onRmsChanged(rmsdB: Float) {}

            // Raw audio arrived: not kept — the recogniser owns
            // the listening.
            override fun onBufferReceived(buffer: ByteArray?) {}

            // The speech in the file ended: the results (or an
            // error) follow on their own callbacks.
            override fun onEndOfSpeech() {}

            // Partial answers are off (EXTRA_PARTIAL_RESULTS), so
            // this never carries the flight's answer.
            override fun onPartialResults(partialResults: Bundle?) {}

            // A recogniser event: none of them answer the flight.
            override fun onEvent(eventType: Int, params: Bundle?) {}

            override fun onResults(results: Bundle?) {
                // The best answer's text (the first of the
                // recogniser's alternatives).
                val text = results
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()
                    ?.trim()
                    .orEmpty()
                // Nothing heard in this chunk: an empty answer,
                // not a failure (see the note above).
                if (text.isEmpty()) {
                    finishCaptionSuccess(null)
                    return
                }
                // The word timings, when the recogniser sent
                // parts (Android 14 / API 34 brought
                // RecognitionPart): each part carries its word
                // and its START; a word's end is the next word's
                // start, and the last word runs to the chunk's
                // end — the duration Dart sent for exactly this.
                var words: List<Map<String, Any>>? = null
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                    results != null
                ) {
                    // The parts, in spoken order.
                    val parts = results.getParcelableArrayList(
                        SpeechRecognizer.RECOGNITION_PARTS,
                        RecognitionPart::class.java
                    )
                    if (!parts.isNullOrEmpty()) {
                        // The well-formed parts (a part with no
                        // word in it carries no timing to keep).
                        val usable = parts.filter {
                            !it.rawText.isNullOrBlank()
                        }
                        if (usable.isNotEmpty()) {
                            words = usable.mapIndexed { index, part ->
                                // This word's end: the next part's
                                // start, or the chunk's end.
                                val endMs = if (index + 1 < usable.size) {
                                    usable[index + 1].timestampMillis
                                } else {
                                    durationMs.toLong()
                                }
                                mapOf(
                                    "word" to part.rawText.trim(),
                                    "startMs" to part.timestampMillis,
                                    "endMs" to endMs
                                )
                            }
                        }
                    }
                }
                // The segment: the heard text, its first word's
                // start (or the chunk's start when no parts came),
                // the chunk's end as its end, and the words when
                // they came.
                finishCaptionSuccess(
                    mapOf(
                        "text" to text,
                        "startMs" to (words?.firstOrNull()
                            ?.get("startMs") ?: 0L),
                        "endMs" to durationMs,
                        "words" to words
                    )
                )
            }

            override fun onError(error: Int) {
                when (error) {
                    // No speech matched in this chunk, or the
                    // chunk's speech ran out: an empty answer for
                    // THIS chunk (see the note above).
                    SpeechRecognizer.ERROR_NO_MATCH,
                    SpeechRecognizer.ERROR_SPEECH_TIMEOUT ->
                        finishCaptionSuccess(null)
                    // The permission was refused at the service:
                    // the same named failure as the pre-check.
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                        finishCaptionError(
                            "noPermission",
                            "Microphone permission is needed for " +
                                "on-device captions."
                        )
                    // The language is not among the listener's:
                    // named, in the channel's own words.
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED ->
                        finishCaptionError(
                            "languageNotSupported",
                            "The language is not supported by this " +
                                "phone's speech listener."
                        )
                    // The language is known but its pack is not on
                    // the phone: named — never downloaded here.
                    SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                        finishCaptionError(
                            "languageNotDownloaded",
                            "The language is not downloaded on this " +
                                "phone."
                        )
                    // Everything else: the recogniser's own error
                    // code is the real reason available — it is
                    // named, not hidden behind a generic "failed".
                    else -> finishCaptionError(
                        "recognizerFailed",
                        "The phone's speech listener stopped " +
                            "(error $error)."
                    )
                }
            }
        }
    }

    // The WAV file's PCM payload, written to its own file in the
    // cache: the audio-source extra promises RAW PCM (the format
    // extras describe samples, not a container), so the WAV's
    // header chunks are walked and the "data" chunk's bytes —
    // the samples themselves — are what the recogniser is fed.
    // Throws with the real reason when the file is not a WAV
    // this reader understands (the Dart side extracted it, so
    // this is a guard, not an expectation).
    private fun captionPcmPayload(wavFile: File): File {
        // The whole chunk file (a minute of 16 kHz mono PCM is
        // under two megabytes — small enough to hold whole).
        val bytes = wavFile.readBytes()
        // The RIFF header: "RIFF", a size, "WAVE" — twelve bytes
        // before the first sub-chunk.
        if (bytes.size < 44 ||
            String(bytes, 0, 4, Charsets.US_ASCII) != "RIFF" ||
            String(bytes, 8, 4, Charsets.US_ASCII) != "WAVE"
        ) {
            throw IllegalStateException(
                "The extracted audio was not a WAV file."
            )
        }
        // Walk the sub-chunks (id + little-endian size + payload,
        // payloads padded to even sizes) looking for "data".
        var offset = 12
        while (offset + 8 <= bytes.size) {
            // This sub-chunk's id and payload size.
            val id = String(bytes, offset, 4, Charsets.US_ASCII)
            val size = (bytes[offset + 4].toInt() and 0xFF) or
                ((bytes[offset + 5].toInt() and 0xFF) shl 8) or
                ((bytes[offset + 6].toInt() and 0xFF) shl 16) or
                ((bytes[offset + 7].toInt() and 0xFF) shl 24)
            // The payload's first byte.
            val payload = offset + 8
            if (id == "data") {
                // The payload, bounded by the file (a header that
                // promises more than the file holds is read as
                // what is actually there).
                val length = minOf(size, bytes.size - payload)
                // The payload as its own file in the cache.
                val pcmFile = File(cacheDir, "caption_audio.pcm")
                pcmFile.writeBytes(bytes.copyOfRange(payload, payload + length))
                return pcmFile
            }
            // On to the next sub-chunk (payload + its even pad).
            offset = payload + size + (size and 1)
        }
        // No data chunk anywhere: not a WAV this reader can feed.
        throw IllegalStateException(
            "The extracted WAV held no audio data."
        )
    }

    // Stops the listening in flight (the sheet's Cancel): the
    // recogniser is cancelled and the pending Dart result is
    // answered with the 'cancelled' error, so the sheet can say
    // the captions were not changed. With nothing in flight this
    // is a harmless no-op.
    private fun cancelCaptions() {
        // Nothing in flight: nothing to stop.
        if (captionResult == null) return
        // Stop the recogniser itself first…
        try {
            captionRecognizer?.cancel()
        } catch (e: Exception) {
            // A recogniser that refuses to cancel is still
            // destroyed by the finish below; the cancel stands.
        }
        // …then answer the pending ask as cancelled.
        finishCaptionError(
            "cancelled",
            "Listening was cancelled."
        )
    }

    // Answers the pending Dart result with a segment (or null)
    // and releases the flight's resources. Guarded by the
    // pending result's presence: a late listener callback after
    // a cancel finds nothing to answer and does nothing.
    private fun finishCaptionSuccess(value: Any?) {
        // The result to answer (null when the flight is spent).
        val pending = captionResult ?: return
        captionResult = null
        cleanupCaptions()
        pending.success(value)
    }

    // Answers the pending Dart result with a named failure and
    // releases the flight's resources (see finishCaptionSuccess).
    private fun finishCaptionError(code: String, message: String) {
        // The result to answer (null when the flight is spent).
        val pending = captionResult ?: return
        captionResult = null
        cleanupCaptions()
        pending.error(code, message, null)
    }

    // Releases everything one flight holds: the recogniser is
    // destroyed, the audio descriptor closed (the audio-source
    // contract makes that THIS side's job), and the temporary
    // PCM file deleted — no extracted audio is left behind.
    private fun cleanupCaptions() {
        try {
            captionRecognizer?.destroy()
        } catch (e: Exception) {
            // A recogniser already gone needs no destroying.
        }
        captionRecognizer = null
        try {
            captionPfd?.close()
        } catch (e: Exception) {
            // A descriptor already closed needs no closing.
        }
        captionPfd = null
        // The temporary PCM payload goes with the flight.
        captionPcmFile?.delete()
        captionPcmFile = null
    }
}
