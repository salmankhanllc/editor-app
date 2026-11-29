// fakes.dart — test doubles shared by the test files.
//
// MemoryKeyValueStore is the in-memory KeyValueStore the account
// and defaults stores are tested against: same contract as the
// SharedPreferences-backed production store, but the "storage" is
// a plain map the test can inspect (e.g. to prove no plain password
// is ever written).
//
// FakeThumbnailService hands timeline cards canned frame files (or
// none), so widget tests exercise the filmstrip without ever
// spawning a real ffmpeg extraction.
//
// FakeFilterPreviewService hands the Filters panel's tiles a canned
// graded picture (or none), so widget tests exercise the visual
// library without ever spawning a real render.
//
// FakePhotoPreviewService does the same for the photo editor (its
// preview and its Filters tiles), and FakeFfmpegRunner "renders"
// an export by writing dummy bytes where the output was asked for,
// so save flows can be exercised end to end in widget tests.

import 'dart:io';

import 'package:editor/account/key_value_store.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/filter_preview_service.dart';
import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/video_filter.dart';

// A KeyValueStore whose strings live in a public in-memory map.
class MemoryKeyValueStore implements KeyValueStore {
  // The stored strings, keyed exactly as the stores key them.
  final Map<String, String> data = {};

  @override
  Future<String?> getString(String key) async => data[key];

  @override
  Future<void> setString(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    data.remove(key);
  }
}

// A ThumbnailService that answers with the same canned frame files
// for every clip. The default (no frames) is the extraction-failed
// world: cards keep their plain icon look. Pass real image files to
// see the filmstrip.
class FakeThumbnailService implements ThumbnailService {
  FakeThumbnailService([this.frames = const []]);

  // The frame files handed back for any clip.
  final List<File> frames;

  @override
  Future<List<File>> thumbnailsFor(Clip clip) async => frames;
}

// A FilterPreviewService that answers with the same canned picture
// for every clip + preset. The default (null) is the render-failed
// world: tiles keep their name-only look. Pass a real image file
// to see graded pictures on the tiles.
class FakeFilterPreviewService implements FilterPreviewService {
  FakeFilterPreviewService([this.preview]);

  // The picture handed back for any clip + preset.
  final File? preview;

  @override
  Future<File?> previewFor(Clip clip, VideoFilterPreset preset) async =>
      preview;
}

// A PhotoPreviewService that answers with the same canned picture
// for every photo edit. The default (null) is the render-failed
// world: the photo screen keeps showing the plain photo. Pass a
// real image file to see the graded picture in the preview.
class FakePhotoPreviewService implements PhotoPreviewService {
  FakePhotoPreviewService([this.preview]);

  // The picture handed back for any photo edit.
  final File? preview;

  @override
  Future<File?> previewFor(PhotoEdit edit) async => preview;
}

// An FfmpegRunner that never runs anything: it writes dummy bytes
// to the requested output path and reports success, so a save or
// export flow can run end to end in a widget test. The argument
// lists it was given are recorded for assertions.
class FakeFfmpegRunner implements FfmpegRunner {
  // Every argument list this runner was asked to run, in order.
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // Remember the call for the test's assertions.
    calls.add(arguments);
    // A finished render leaves a file behind — write dummy bytes
    // where the output was asked for, like a real render would.
    await File(outputPath).writeAsBytes(const [1, 2, 3]);
    // Progress completes, like a real render's does.
    onProgress?.call(1.0);
    return ExportResult(success: true, outputPath: outputPath);
  }
}
