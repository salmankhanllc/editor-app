// app_installer.dart — the Dart side of the "editor/installer" platform
// channel: asks the Android side (MainActivity.kt) to open the system
// installer for a downloaded APK file.
//
// Android only. On other platforms the channel has no handler, so the
// calls fail with a MissingPluginException — the Updates screen shows
// that real error text instead of hiding it (LESSONS.md rule 3).

import 'package:flutter/services.dart';

// The three ways an install attempt can end.
enum InstallOutcome {
  // The system installer opened; the user finishes by tapping "Install"
  // on Android's own screen.
  started,

  // Android blocked the install because this app is not yet allowed to
  // install other apps. The settings page for that permission was opened
  // instead; the user must allow it there, come back, and tap Update
  // again.
  needsPermission,

  // Anything else went wrong; [InstallResult.message] carries the real
  // error text to show the user.
  failed,
}

// The result of one install attempt: what happened + a plain message.
class InstallResult {
  // Which of the three outcomes happened.
  final InstallOutcome outcome;

  // Plain-words explanation for the user (the real error text when the
  // outcome is InstallOutcome.failed).
  final String message;

  const InstallResult(this.outcome, this.message);
}

// Thin wrapper over the platform channel, so the rest of the app never
// touches MethodChannel directly.
class AppInstaller {
  // The channel the Android side listens on — the name must match
  // MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/installer');

  // Asks Android to install the APK at [apkPath].
  //
  // The Android side answers with a short code string:
  //   "started"          -> the installer UI is on screen now
  //   "needs_permission" -> the unknown-apps settings page was opened
  // Any platform error is caught and returned as InstallOutcome.failed
  // with the platform's own message, so the user sees the real reason.
  Future<InstallResult> installApk(String apkPath) async {
    try {
      final code = await _channel.invokeMethod<String>(
        'installApk',
        {'path': apkPath},
      );
      switch (code) {
        case 'started':
          return const InstallResult(
            InstallOutcome.started,
            'The installer has opened — tap "Install" there to finish.',
          );
        case 'needs_permission':
          return const InstallResult(
            InstallOutcome.needsPermission,
            'Allow installs from this app, then come back and tap '
            '"Update now" again.',
          );
        default:
          // An answer we do not recognise is still reported honestly.
          return InstallResult(
            InstallOutcome.failed,
            'Unexpected answer from the installer: $code',
          );
      }
    } on PlatformException catch (e) {
      // The Android side's own error message, shown as-is.
      return InstallResult(
        InstallOutcome.failed,
        e.message ?? e.toString(),
      );
    } catch (e) {
      // e.g. MissingPluginException on non-Android platforms.
      return InstallResult(InstallOutcome.failed, e.toString());
    }
  }

  // The app's real cache directory on Android (Context.getCacheDir()).
  //
  // This is the folder <cache-path> in res/xml/file_paths.xml covers,
  // so a file saved here can be handed to the system installer through
  // the FileProvider. Dart's Directory.systemTemp is NOT this folder on
  // Android (it is the app's code_cache, which the FileProvider does
  // not cover — the v2.0.0 in-app update failed exactly there), so the
  // update download must ask for this path instead.
  //
  // Returns null when the platform cannot answer (non-Android, channel
  // error) — the caller then falls back to Directory.systemTemp.
  Future<String?> cacheDirPath() async {
    try {
      return await _channel.invokeMethod<String>('cacheDirPath');
    } catch (_) {
      // No answer is not fatal: the download can still try the
      // platform temp directory as a fallback.
      return null;
    }
  }

  // True when Android currently allows this app to install APKs.
  // (Before Android 8 there is no such per-app permission — always true.)
  Future<bool> canInstall() async {
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      // If the platform cannot answer, do not block the flow on it:
      // installApk itself checks again and reports properly.
      return true;
    }
  }

  // Opens Android's settings page where the user can allow this app to
  // install other apps. Returns false when the platform cannot open it.
  Future<bool> openInstallSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openInstallSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }
}
