// MainActivity.kt — the app's Android activity.
//
// Besides Flutter's own startup, this file hosts three platform channels:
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

package com.sal.editor

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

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
                    else -> result.notImplemented()
                }
            }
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
}
