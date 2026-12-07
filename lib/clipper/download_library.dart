// download_library.dart — the PlayCut home's
// DOWNLOADS record (wave 90): every download that
// lands on the home is written down here — its file,
// its title and its facts — so the home can list the
// user's downloads and offer them to Batch Clips.
//
// WHY THIS EXISTS. A landed download used to be
// reachable only while its panel stood on the home:
// start over, and the home forgot it (the file stayed
// on the phone, but nothing listed it). Batch Clips
// needs a list to pick from, and a list needs a
// memory — this is it. The record is written the
// moment a download lands (the home's own landings,
// and the channel screen's while it stands over the
// home), keyed by the file's path: landing the same
// file again refreshes its record, never duplicates
// it.
//
// The record is a safety net, never a gate (the
// app's standing rule): a store that cannot write
// simply does not — the download still lands, the
// list just does not grow. A record whose file has
// left the phone is pruned when the list is read:
// the list never offers a video that is not there.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// One landed download, as the home remembers it:
/// the facts the downloads list and Batch Clips
/// speak in — the same facts the Make Clips sheet is
/// handed for one video.
class DownloadRecord {
  /// The downloaded file's full path (the record's
  /// key).
  final String filePath;

  /// The video's own title.
  final String title;

  /// The video's length.
  final Duration duration;

  /// The downloaded frame's size in pixels.
  final int width;
  final int height;

  /// The video's channel, when the fetch stated one.
  final String? author;

  /// The video's view count, when the fetch stated
  /// one (the Fact card's counting fact).
  final int? viewCount;

  /// When the download landed (milliseconds since
  /// the epoch): the list stands newest first.
  final int landedAtMs;

  const DownloadRecord({
    required this.filePath,
    required this.title,
    required this.duration,
    required this.width,
    required this.height,
    this.author,
    this.viewCount,
    required this.landedAtMs,
  });

  /// This record as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'filePath': filePath,
    'title': title,
    'durationMs': duration.inMilliseconds,
    'width': width,
    'height': height,
    'author': author,
    'viewCount': viewCount,
    'landedAtMs': landedAtMs,
  };

  /// A record read back from [toJson]'s values.
  factory DownloadRecord.fromJson(Map<String, Object?> json) {
    return DownloadRecord(
      filePath: json['filePath'] as String? ?? '',
      title: json['title'] as String? ?? '',
      duration: Duration(
        milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
      ),
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      author: json['author'] as String?,
      viewCount: (json['viewCount'] as num?)?.toInt(),
      landedAtMs: (json['landedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// What every downloads record store must be able
/// to do. Every method is best-effort (see the file
/// header): load answers what stands (records whose
/// files are gone are pruned), and the writes simply
/// do not happen when they cannot.
abstract class DownloadLibraryStore {
  /// The records that stand, newest first, with the
  /// gone-file ones pruned (in memory and on disk).
  Future<List<DownloadRecord>> load();

  /// Writes [record] down, replacing any record for
  /// the same file.
  Future<void> record(DownloadRecord record);
}

/// Picks the platform's store: the app-files
/// implementation below.
DownloadLibraryStore createDefaultDownloadLibraryStore() =>
    AppDownloadLibraryStore();

/// The production store: downloads.json inside the
/// files folder's clipper subfolder — the downloads'
/// own home, so the memory sits with what it
/// remembers. The folder is asked from the platform
/// through the "editor/storage" channel, the
/// services' own route (tests inject their answer
/// instead).
class AppDownloadLibraryStore implements DownloadLibraryStore {
  /// The platform channel that answers the app's
  /// folders. The name must match MainActivity.kt
  /// exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The files-folder answer, injected by tests
  /// (null = ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppDownloadLibraryStore({Future<String?> Function()? filesDirPath})
    : _filesDirOverride = filesDirPath;

  /// The app's private files folder, asked from the
  /// platform (null when it cannot be answered —
  /// every method then quietly does nothing).
  Future<String?> _filesDir() async {
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      return null;
    }
  }

  /// The clipper folder, created when missing; null
  /// when the files folder itself is unknown.
  Future<Directory?> _folder() async {
    final files = await _filesDir();
    if (files == null) return null;
    final folder = Directory('$files/clipper');
    await folder.create(recursive: true);
    return folder;
  }

  /// The records' file.
  Future<File?> _file() async {
    final folder = await _folder();
    if (folder == null) return null;
    return File('${folder.path}/downloads.json');
  }

  /// Every record on disk, as stored (no pruning):
  /// the read both public methods stand on.
  Future<List<DownloadRecord>> _readAll() async {
    final file = await _file();
    if (file == null || !await file.exists()) return const [];
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) return const [];
    return [
      for (final entry in decoded)
        if (entry is Map)
          DownloadRecord.fromJson(entry.cast<String, Object?>()),
    ];
  }

  /// Writes the whole shelf down.
  Future<void> _writeAll(List<DownloadRecord> records) async {
    final file = await _file();
    if (file == null) return;
    await file.writeAsString(
      jsonEncode([for (final record in records) record.toJson()]),
    );
  }

  @override
  Future<List<DownloadRecord>> load() async {
    try {
      final all = await _readAll();
      // The standing records: the ones whose files
      // are still on the phone, newest first.
      final standing = [
        for (final record in all)
          if (await File(record.filePath).exists()) record,
      ]..sort((a, b) => b.landedAtMs.compareTo(a.landedAtMs));
      // A pruned shelf is written back pruned, so a
      // gone file is not re-read (and re-pruned) on
      // every open.
      if (standing.length != all.length) {
        await _writeAll(standing);
      }
      return standing;
    } catch (_) {
      // A memory that cannot be read is no memory.
      return const [];
    }
  }

  @override
  Future<void> record(DownloadRecord record) async {
    try {
      final all = await _readAll();
      // The same file's old record goes; the new one
      // stands in its place.
      final next = [
        for (final standing in all)
          if (standing.filePath != record.filePath) standing,
        record,
      ];
      await _writeAll(next);
    } catch (_) {
      // Best-effort (see the file header).
    }
  }
}
