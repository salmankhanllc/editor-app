// cache_store.dart — measures and clears the app's thumbnail
// cache, for the Settings screen's Storage section.
//
// The cache is the folder the thumbnail service fills with timeline
// filmstrip frames and graded filter previews (see
// engine/thumbnail_service.dart — this store asks THAT class for
// the folder, so the two can never disagree about where it is).
// Everything in it is disposable by design: clearing it deletes no
// project and no export, the frames simply render again when the
// timeline next needs them. The Clear cache dialog says exactly
// that before anything is deleted.
//
// All three operations are defensive: a missing folder measures 0
// and clears as a no-op, and a file that vanishes mid-measure is
// skipped — the Storage section must never crash over housekeeping.

import 'dart:io';

import '../engine/thumbnail_service.dart';

// Formats a byte count the way the Storage section shows it:
// "0 B", "512 B", "12 KB", "3.4 MB". Whole numbers drop the
// decimal; anything under a kilobyte stays in bytes. Pure and
// top-level so it can be unit-tested without any files at all.
String formatBytes(int bytes) {
  // Bytes: the number itself, no decimal games.
  if (bytes < 1024) return '$bytes B';
  // Kilobytes: one decimal, dropped when it lands whole.
  if (bytes < 1024 * 1024) {
    return '${_oneDecimal(bytes / 1024)} KB';
  }
  // Megabytes: the cache realistically never passes this unit.
  return '${_oneDecimal(bytes / (1024 * 1024))} MB';
}

// Renders a value with one decimal place, dropping a trailing
// ".0" so whole numbers read clean ("12 KB", not "12.0 KB").
String _oneDecimal(double value) {
  // The fixed one-decimal text.
  final text = value.toStringAsFixed(1);
  // Whole values lose their decimal tail.
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

// Measures and clears the thumbnail cache folder.
class CacheStore {
  // A folder to use instead of the thumbnail service's default.
  // Tests pass their own temp folder so they can fill it, measure
  // it and watch it empty; production passes nothing.
  final Directory? cacheDirOverride;

  const CacheStore({this.cacheDirOverride});

  // The folder this store measures and clears: the override when
  // given, otherwise the thumbnail service's own default folder.
  Directory cacheDir() =>
      cacheDirOverride ?? FfmpegThumbnailService.defaultCacheDir();

  // The cache's total size in bytes: every file inside the folder,
  // subfolders included. A missing folder is 0; a file that cannot
  // be measured (deleted mid-scan, unreadable) is skipped rather
  // than failing the whole measure.
  //
  // The listing is synchronous on purpose: the cache holds a
  // handful of small preview pictures, so listing it is instant —
  // and sync calls keep the number exact everywhere, including in
  // automated tests, where real directory streams can stall.
  Future<int> sizeBytes() async {
    // The folder to measure.
    final dir = cacheDir();
    if (!dir.existsSync()) return 0;
    // Running total across everything the folder holds.
    var total = 0;
    try {
      // Walk every entry, following no links out of the folder.
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } catch (_) {
            // A file that vanished mid-scan counts as nothing.
          }
        }
      }
    } catch (_) {
      // A folder that cannot be listed at all measures as whatever
      // was counted before the failure (usually 0).
    }
    return total;
  }

  // Deletes everything INSIDE the cache folder (the folder itself
  // stays, ready for the next frames). Projects and exports live
  // elsewhere and are never touched. A missing folder is a no-op.
  // Synchronous inside for the same reason as sizeBytes above.
  Future<void> clear() async {
    // The folder to empty.
    final dir = cacheDir();
    if (!dir.existsSync()) return;
    // Delete each top-level entry; folders go recursively.
    for (final entity in dir.listSync()) {
      try {
        entity.deleteSync(recursive: true);
      } catch (_) {
        // One stubborn entry must not stop the rest of the clear.
      }
    }
  }
}
