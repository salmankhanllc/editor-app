// clip_srt.dart — WAVE 91: a finished clip's
// captions as a standard .srt file. The render
// itself builds the text (engine/
// direct_clip_service.dart): the clip's caption
// words grouped into lines exactly the way the
// captions display them, with their timings
// already remapped through whatever maps the clip
// used (Cut the Pauses' cut map, the Hook Teaser's
// shift — the strip the viewer watches is built
// from the same cues, so the file matches the clip
// the viewer has, never the uncut source). The
// text rides on the MadeClip (models/direct_clip
// .dart), so a clip restored from its session can
// still export its captions.
//
// This file is only the delivery: write the text
// beside the clip and hand it to the phone's share
// sheet through the standing MediaSaver route (the
// same one covers travel by) — the user then saves
// or sends the .srt wherever their posting flow
// wants it. A clip with no words never reaches
// here: the sheet checks first and explains
// plainly instead of writing an empty file; the
// throw below is the backstop for any other
// caller.

import 'dart:io';

import '../models/direct_clip.dart';
import '../storage/media_saver.dart';

/// An SRT export failure with the real reason in
/// [message]; toString() returns just the message,
/// so showing it never adds "Exception:" noise.
class ClipSrtException implements Exception {
  /// The real reason, in plain words.
  final String message;

  const ClipSrtException(this.message);

  @override
  String toString() => message;
}

/// The seam the Make Clips sheet exports a clip's
/// captions through — an interface so the sheet's
/// tests can stand a recording fake in for the real
/// file-and-share work.
abstract class ClipSrtExporter {
  /// Exports [clip]'s caption text (.srt) and
  /// answers where the written file stands.
  Future<String> export({required MadeClip clip});
}

/// The real exporter: the .srt written next to the
/// clip's own file (same folder, same name, the
/// .srt ending), then handed to the share sheet
/// via MediaSaver.shareFile — the standing route
/// every share in this app travels.
class AppClipSrtExporter implements ClipSrtExporter {
  // The saver the share travels by (the real one
  // unless a test hands another in).
  final MediaSaver _saver;

  AppClipSrtExporter({MediaSaver? saver}) : _saver = saver ?? MediaSaver();

  @override
  Future<String> export({required MadeClip clip}) async {
    // The clip's caption text — the sheet checks
    // before calling, but no caller may ever write
    // an empty caption file (see the header).
    final srt = clip.captionsSrt;
    if (srt == null || srt.trim().isEmpty) {
      throw const ClipSrtException(
        'This clip has no caption words to save.',
      );
    }
    // The .srt's path: the clip's own folder, the
    // clip's own name with the ending swapped, so
    // the pair stay together wherever the clip is.
    final clipFile = File(clip.filePath);
    final name = clipFile.uri.pathSegments.last;
    final stem = name.contains('.')
        ? name.substring(0, name.lastIndexOf('.'))
        : name;
    final out = File('${clipFile.parent.path}/$stem.srt');
    try {
      await out.writeAsString(srt);
    } catch (e) {
      // The write's own failure, in plain words.
      throw ClipSrtException('The caption file could not be written: $e');
    }
    // The share sheet: the user picks where the
    // file goes (a drive, a chat, a files app).
    // A share failure throws MediaSaveException
    // with the platform's own words, shown as-is.
    await _saver.shareFile(out.path);
    return out.path;
  }
}
