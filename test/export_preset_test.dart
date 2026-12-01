// export_preset_test.dart — unit tests for the named EXPORT
// PRESETS (v2.2.0 wave 27): the model's JSON round-trip and
// lenient load, the DELTA semantics (null = the project's own
// setting; applying a preset never touches the project), the
// three built-ins as data, the file-name token renderer
// (known tokens replaced, unknown ones left as-is and
// reported, everything sanitised for the Gallery), the user
// store's cap / order / lenient habits, and the command
// builder proofs: no preset (or an all-null preset) builds
// byte-identical commands, and a preset export's arguments
// differ from the plain export's ONLY in the overridden knobs.

import 'dart:convert';

import 'package:editor/engine/ffmpeg_command_builder.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/export_preset.dart';
import 'package:editor/models/project.dart';
import 'package:editor/storage/export_preset_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fully-set user preset used across the tests: every knob
  // overridden, a pattern using three tokens.
  const full = ExportPreset(
    id: 'user-123',
    name: 'Reels',
    kind: ExportPresetKind.draft,
    canvasSize: (width: 720, height: 1280),
    quality: ExportQuality.p720,
    evenOutLoudness: true,
    filenamePattern: '{project}-{kind}-{time}',
  );

  // A preset overriding nothing at all: every knob null.
  const empty = ExportPreset(
    id: 'user-0',
    name: 'Blank',
    kind: ExportPresetKind.video,
  );

  group('ExportPreset JSON', () {
    test('a fully-set preset round-trips whole', () {
      // Out to JSON and back through the lenient parser.
      final back = ExportPreset.tryParse(full.toJson());
      expect(back, isNotNull);
      expect(back!.id, 'user-123');
      expect(back.name, 'Reels');
      expect(back.kind, ExportPresetKind.draft);
      // The canvas size survives as a size.
      expect(back.canvasSize, (width: 720, height: 1280));
      expect(back.quality, ExportQuality.p720);
      expect(back.evenOutLoudness, isTrue);
      expect(back.filenamePattern, '{project}-{kind}-{time}');
      // And the whole map re-encodes identically.
      expect(jsonEncode(back.toJson()), jsonEncode(full.toJson()));
    });

    test('an all-null preset round-trips with its nulls intact', () {
      final back = ExportPreset.tryParse(empty.toJson());
      expect(back, isNotNull);
      expect(back!.canvasSize, isNull);
      expect(back.quality, isNull);
      expect(back.evenOutLoudness, isNull);
      // The default pattern rides along.
      expect(back.filenamePattern, ExportPreset.defaultFilenamePattern);
    });

    test('tryParse refuses entries without a usable id or name', () {
      // Not a map at all.
      expect(ExportPreset.tryParse(null), isNull);
      expect(ExportPreset.tryParse('a string'), isNull);
      expect(ExportPreset.tryParse(42), isNull);
      // No id, blank id, no name, blank name.
      expect(ExportPreset.tryParse({'name': 'X'}), isNull);
      expect(ExportPreset.tryParse({'id': ' ', 'name': 'X'}), isNull);
      expect(ExportPreset.tryParse({'id': 'u1'}), isNull);
      expect(ExportPreset.tryParse({'id': 'u1', 'name': ''}), isNull);
    });

    test('tryParse degrades knob by knob (lenient legacy load)', () {
      // A save from a hypothetical older/newer shape: unknown
      // kind, unknown quality, a misshapen size, a non-bool
      // even-out, no pattern at all.
      final back = ExportPreset.tryParse({
        'id': 'user-9',
        'name': 'Old',
        'kind': 'hologram',
        'canvasSize': {'width': 'wide', 'height': 100},
        'quality': 'p4k',
        'evenOutLoudness': 'yes',
      });
      expect(back, isNotNull);
      // Unknown kind reads as the main video kind.
      expect(back!.kind, ExportPresetKind.video);
      // Misshapen size and unknown quality read as "project's
      // own" (null), the non-bool even-out too.
      expect(back.canvasSize, isNull);
      expect(back.quality, isNull);
      expect(back.evenOutLoudness, isNull);
      // A missing pattern reads as the default pattern.
      expect(back.filenamePattern, ExportPreset.defaultFilenamePattern);
    });
  });

  group('delta semantics', () {
    // The project the deltas are measured against: landscape,
    // sharp quality, even-out OFF.
    const project = Project(
      clips: [],
      canvas: CanvasPreset.landscape169,
      quality: ExportQuality.p1080,
      evenOutLoudness: false,
    );

    test('an all-null preset returns the project ITSELF', () {
      // Identity, not just equality: callers keyed on the
      // project object (the sound check's staleness rule) must
      // not be disturbed by a knob-less preset.
      expect(identical(empty.projectForExport(project), project), isTrue);
    });

    test('a canvas-only preset also returns the project itself', () {
      // The canvas size is not a project field — it reaches the
      // builder as an override, never through the project.
      const canvasOnly = ExportPreset(
        id: 'user-c',
        name: 'Canvas only',
        kind: ExportPresetKind.video,
        canvasSize: (width: 1080, height: 1920),
      );
      expect(
        identical(canvasOnly.projectForExport(project), project),
        isTrue,
      );
    });

    test('set knobs override, null knobs inherit', () {
      // Quality + even-out set, on the landscape p1080 project.
      const preset = ExportPreset(
        id: 'user-q',
        name: 'Softer',
        kind: ExportPresetKind.video,
        quality: ExportQuality.p720,
        evenOutLoudness: true,
      );
      final view = preset.projectForExport(project);
      // The two set knobs took the preset's values...
      expect(view.quality, ExportQuality.p720);
      expect(view.evenOutLoudness, isTrue);
      // ...everything else is the project's own, untouched...
      expect(view.canvas, CanvasPreset.landscape169);
      expect(view.clips, project.clips);
      // ...and the project itself did not change (it cannot —
      // but the view being a copy is the promise, so pin it).
      expect(project.quality, ExportQuality.p1080);
      expect(project.evenOutLoudness, isFalse);
      // A quality-only preset inherits the project's even-out.
      const qualityOnly = ExportPreset(
        id: 'user-q2',
        name: 'Quality only',
        kind: ExportPresetKind.video,
        quality: ExportQuality.p720,
      );
      expect(
        qualityOnly.projectForExport(project).evenOutLoudness,
        isFalse,
      );
    });
  });

  group('the built-ins', () {
    test('three built-ins ship as data, in panel order', () {
      expect(
        ExportPreset.builtIns.map((p) => p.name),
        ['For TikTok', 'For WhatsApp', 'Small file'],
      );
      // Distinct ids, all marked built-in, all video kind.
      expect(
        ExportPreset.builtIns.map((p) => p.id).toSet().length,
        3,
      );
      for (final preset in ExportPreset.builtIns) {
        expect(preset.isBuiltIn, isTrue);
        expect(preset.kind, ExportPresetKind.video);
      }
      // A user preset is never a built-in.
      expect(full.isBuiltIn, isFalse);
      expect(empty.isBuiltIn, isFalse);
    });

    test('For TikTok: 9:16 at 1080p, sharp, even-out on', () {
      const preset = ExportPreset.forTikTok;
      expect(preset.canvasSize, (width: 1080, height: 1920));
      expect(preset.quality, ExportQuality.p1080);
      expect(preset.evenOutLoudness, isTrue);
    });

    test('For WhatsApp: project canvas, medium quality, even-out on',
        () {
      const preset = ExportPreset.forWhatsApp;
      // No fixed canvas: the project's own shape is kept.
      expect(preset.canvasSize, isNull);
      // "Medium" in the app's two steps is the 720p step.
      expect(preset.quality, ExportQuality.p720);
      expect(preset.evenOutLoudness, isTrue);
    });

    test('Small file: project canvas at 720p, even-out off', () {
      const preset = ExportPreset.smallFile;
      expect(preset.canvasSize, isNull);
      expect(preset.quality, ExportQuality.p720);
      expect(preset.evenOutLoudness, isFalse);
    });
  });

  group('file-name tokens', () {
    // The fixed "now" every render below uses: 30 Nov 2026,
    // 22:45:01 — the dated names' own example moment.
    final when = DateTime(2026, 11, 30, 22, 45, 1);

    // Renders with the shared facts, varying the pattern.
    RenderedExportName render(
      String pattern, {
      String projectName = 'My Project',
      String presetName = 'For TikTok',
      ExportPresetKind kind = ExportPresetKind.video,
      String extension = 'mp4',
    }) {
      return renderExportFilename(
        pattern: pattern,
        projectName: projectName,
        presetName: presetName,
        kind: kind,
        when: when,
        extension: extension,
      );
    }

    test('the default pattern renders project, preset and date', () {
      final rendered = render(ExportPreset.defaultFilenamePattern);
      // Spaces in the values became underscores (sanitised).
      expect(rendered.name, 'My_Project_For_TikTok_20261130.mp4');
      expect(rendered.unknownTokens, isEmpty);
    });

    test('time and kind tokens render in their formats', () {
      expect(
        render('{time}_{kind}').name,
        '224501_video.mp4',
      );
      // The kind token speaks the RENDER's kind, not the
      // preset's home kind.
      expect(
        render('{kind}', kind: ExportPresetKind.audioOnly).name,
        'audioOnly.mp4',
      );
      expect(
        render('{kind}', kind: ExportPresetKind.gif, extension: 'gif')
            .name,
        'gif.gif',
      );
    });

    test('unknown tokens stay as-is and are reported', () {
      final rendered = render('{project}_{foo}');
      // The unknown word is in the name, braces and all...
      expect(rendered.name, 'My_Project_{foo}.mp4');
      // ...and reported, as typed.
      expect(rendered.unknownTokens, ['{foo}']);
      // The dialog's helper agrees, and dedupes repeats.
      expect(
        unknownExportTokens('{foo} and {bar} and {foo} and {date}'),
        ['{foo}', '{bar}'],
      );
      // Known words and plain text are never "unknown".
      expect(
        unknownExportTokens('{project}_{preset}_{kind}_{date}_{time}'),
        isEmpty,
      );
      expect(unknownExportTokens('plain name, no braces'), isEmpty);
    });

    test('sanitising kills path separators and other unsafe marks',
        () {
      // A project name carrying a path and punctuation.
      final rendered = render(
        '{project}',
        projectName: 'a/b\\c:d e*f?',
      );
      expect(rendered.name, 'a_b_c_d_e_f_.mp4');
      // No separator of either flavour survives anywhere.
      expect(rendered.name, isNot(contains('/')));
      expect(rendered.name, isNot(contains('\\')));
    });

    test('the extension is appended once, never doubled', () {
      // A pattern that spells the extension itself.
      expect(render('{project}.mp4').name, 'My_Project.mp4');
      // And one that does not gets it appended.
      expect(render('{project}').name, 'My_Project.mp4');
    });
  });

  group('ExportPresetStore', () {
    // One sound user preset per name, minted the way the panel
    // mints them (id from the clock, here faked per index).
    ExportPreset userPreset(int n) => ExportPreset(
          id: 'user-$n',
          name: 'Preset $n',
          kind: ExportPresetKind.video,
          quality: ExportQuality.p720,
        );

    test('an untouched store reads as an empty shelf', () async {
      final store = ExportPresetStore(MemoryKeyValueStore());
      expect(await store.load(), isEmpty);
    });

    test('addPreset saves under presets.exports, newest first',
        () async {
      final kv = MemoryKeyValueStore();
      final store = ExportPresetStore(kv);
      await store.addPreset(userPreset(1));
      final shelf = await store.addPreset(userPreset(2));
      // The newest leads the shelf.
      expect(shelf.map((p) => p.name), ['Preset 2', 'Preset 1']);
      // And it really persisted under the one key, readable by
      // a fresh store over the same kv.
      expect(kv.data.containsKey(ExportPresetStore.presetsKey), isTrue);
      final reread = await ExportPresetStore(kv).load();
      expect(reread.map((p) => p.name), ['Preset 2', 'Preset 1']);
      // The built-ins are NOT in the store — they are data.
      expect(reread.any((p) => p.isBuiltIn), isFalse);
    });

    test('the cap keeps 12 presets and drops the OLDEST', () async {
      final kv = MemoryKeyValueStore();
      final store = ExportPresetStore(kv);
      // Save one preset past the cap.
      for (var i = 1; i <= ExportPresetStore.maxPresets + 1; i++) {
        await store.addPreset(userPreset(i));
      }
      final shelf = await store.load();
      expect(shelf.length, ExportPresetStore.maxPresets);
      expect(shelf.first.name, 'Preset ${ExportPresetStore.maxPresets + 1}');
      expect(shelf.map((p) => p.name), isNot(contains('Preset 1')));
      expect(shelf.last.name, 'Preset 2');
    });

    test('deletePreset removes by id and only by id', () async {
      final kv = MemoryKeyValueStore();
      final store = ExportPresetStore(kv);
      // Two presets sharing a NAME (a delete must not take the
      // wrong twin — it matches the id alone).
      await store.addPreset(userPreset(1));
      final twin = ExportPreset(
        id: 'user-twin',
        name: 'Preset 1',
        kind: ExportPresetKind.video,
      );
      await store.addPreset(twin);
      // Delete the twin by its own value.
      final after = await store.deletePreset(twin);
      expect(after.map((p) => p.id), ['user-1']);
      // Deleting a preset that is not there changes nothing.
      final unchanged = await store.deletePreset(userPreset(99));
      expect(unchanged.map((p) => p.id), ['user-1']);
    });

    test('load skips junk entries and survives a junk save', () async {
      final kv = MemoryKeyValueStore();
      final store = ExportPresetStore(kv);
      // Not JSON: reads as empty, never throws.
      kv.data[ExportPresetStore.presetsKey] = 'not json at all';
      expect(await store.load(), isEmpty);
      // JSON but not a list: reads as empty.
      kv.data[ExportPresetStore.presetsKey] = '{"name":"x"}';
      expect(await store.load(), isEmpty);
      // A list of junk around one sound entry: the junk drops
      // out (no id, no name, not a map), the sound one survives.
      kv.data[ExportPresetStore.presetsKey] = jsonEncode([
        42,
        'a string',
        {'name': 'No id'},
        {'id': 'user-x'},
        userPreset(7).toJson(),
      ]);
      final shelf = await store.load();
      expect(shelf.map((p) => p.name), ['Preset 7']);
    });
  });

  group('builder proofs', () {
    final builder = FfmpegCommandBuilder();

    // The plain project every proof starts from: one landscape
    // clip with audio, 16:9 at 1080p, even-out OFF, everything
    // else default.
    Project plainProject() {
      return Project(
        canvas: CanvasPreset.landscape169,
        quality: ExportQuality.p1080,
        clips: const [
          Clip(
            id: 'a',
            sourcePath: '/videos/a.mp4',
            fileName: 'a.mp4',
            sourceDuration: Duration(seconds: 10),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 2),
            sourceWidth: 1920,
            sourceHeight: 1080,
          ),
        ],
      );
    }

    // The filter graph of an argument list.
    String graphOf(List<String> args) =>
        args[args.indexOf('-filter_complex') + 1];

    test('no-preset views build byte-identical commands', () {
      final project = plainProject();
      // The all-null preset's view IS the project (identity
      // pinned above) — and building through it changes no
      // argument.
      final viaEmpty = builder.build(
        project: empty.projectForExport(project),
        outputPath: '/out/final.mp4',
        canvasSizeOverride: empty.canvasSize,
      );
      final plain = builder.build(
        project: project,
        outputPath: '/out/final.mp4',
      );
      expect(viaEmpty, plain);
      // The derived builders: an explicit null override is the
      // same command as no override at all (the pin every
      // wave-27 call site relies on).
      expect(
        builder.buildDraft(
          project: project,
          outputPath: '/out/d.mp4',
          canvasSizeOverride: null,
        ),
        builder.buildDraft(project: project, outputPath: '/out/d.mp4'),
      );
      expect(
        builder.buildGif(
          project: project,
          outputPath: '/out/g.gif',
          canvasSizeOverride: null,
        ),
        builder.buildGif(project: project, outputPath: '/out/g.gif'),
      );
      expect(
        builder.buildAudioOnly(
          project: project,
          outputPath: '/out/a.m4a',
          canvasSizeOverride: null,
        ),
        builder.buildAudioOnly(
          project: project,
          outputPath: '/out/a.m4a',
        ),
      );
      expect(
        builder.buildAudioMeasure(
          project: project,
          outputPath: '/out/m.wav',
          canvasSizeOverride: null,
        ),
        builder.buildAudioMeasure(
          project: project,
          outputPath: '/out/m.wav',
        ),
      );
    });

    test('a canvas-only preset changes only the frame size', () {
      final project = plainProject();
      const preset = ExportPreset(
        id: 'user-c',
        name: 'Tall',
        kind: ExportPresetKind.video,
        canvasSize: (width: 1080, height: 1920),
      );
      final plain = builder.build(
        project: project,
        outputPath: '/out/final.mp4',
      );
      final viaPreset = builder.build(
        project: preset.projectForExport(project),
        outputPath: '/out/final.mp4',
        canvasSizeOverride: preset.canvasSize,
      );
      // Same length, and every argument outside the graph is
      // identical, in order.
      expect(viaPreset.length, plain.length);
      final graphIndex = plain.indexOf('-filter_complex');
      for (var i = 0; i < plain.length; i++) {
        if (i == graphIndex + 1) continue;
        expect(viaPreset[i], plain[i], reason: 'argument $i');
      }
      // Inside the graph, the ONLY difference is the frame
      // size: the preset graph is the plain graph with the
      // canvas dimensions swapped, word for word.
      expect(
        graphOf(viaPreset),
        graphOf(plain).replaceAll('1920:1080', '1080:1920'),
      );
    });

    test('an even-out-only preset adds only the loudnorm stage', () {
      final project = plainProject();
      const preset = ExportPreset(
        id: 'user-e',
        name: 'Even',
        kind: ExportPresetKind.video,
        evenOutLoudness: true,
      );
      final plain = builder.build(
        project: project,
        outputPath: '/out/final.mp4',
      );
      final viaPreset = builder.build(
        project: preset.projectForExport(project),
        outputPath: '/out/final.mp4',
        canvasSizeOverride: preset.canvasSize,
      );
      // The graph gains exactly the loudnorm statement (the
      // builder's own words for the stage) and nothing else.
      expect(
        graphOf(viaPreset),
        '${graphOf(plain)};[aout]loudnorm=I=-14:TP=-1.5:LRA=11,'
        'aresample=48000[afinal]',
      );
      // The finished audio's map label follows the stage...
      expect(
        viaPreset[viaPreset.lastIndexOf('-map') + 1],
        '[afinal]',
      );
      expect(plain[plain.lastIndexOf('-map') + 1], '[aout]');
      // ...and the encoding tail is untouched (same CRF: the
      // quality knob was not the preset's to change).
      expect(
        viaPreset[viaPreset.indexOf('-crf') + 1],
        plain[plain.indexOf('-crf') + 1],
      );
    });

    test('a quality-only preset moves size and CRF together', () {
      final project = plainProject();
      const preset = ExportPreset(
        id: 'user-q',
        name: 'Smaller',
        kind: ExportPresetKind.video,
        quality: ExportQuality.p720,
      );
      final view = preset.projectForExport(project);
      // The view's canvas follows the quality step, as the
      // project's own does.
      expect(view.canvasSize(), (width: 1280, height: 720));
      final viaPreset = builder.build(
        project: view,
        outputPath: '/out/final.mp4',
        canvasSizeOverride: preset.canvasSize,
      );
      // The graph renders at the 720p frame, and the CRF is
      // the 720p step's.
      expect(graphOf(viaPreset), contains('scale=1280:720'));
      expect(viaPreset[viaPreset.indexOf('-crf') + 1], '20');
    });

    test('the sound check measures the preset-applied graph '
        'through the same path', () {
      final project = plainProject();
      // The TikTok built-in on the landscape project: even-out
      // ON in the view, the tall canvas as override.
      const preset = ExportPreset.forTikTok;
      final view = preset.projectForExport(project);
      // The export the check must describe...
      final exportArgs = builder.build(
        project: view,
        outputPath: '/out/final.mp4',
        canvasSizeOverride: preset.canvasSize,
      );
      // ...and the measure command built the wave-27 way.
      final measureArgs = builder.buildAudioMeasure(
        project: view,
        outputPath: '/out/measure.wav',
        canvasSizeOverride: preset.canvasSize,
      );
      // Same inputs, in the same order (everything before the
      // graph): the check measured THIS export, not a variant.
      final exportGraphIndex = exportArgs.indexOf('-filter_complex');
      final measureGraphIndex = measureArgs.indexOf('-filter_complex');
      expect(
        measureArgs.sublist(0, measureGraphIndex),
        exportArgs.sublist(0, exportGraphIndex),
      );
      // The measured graph is the export graph plus the sink —
      // loudnorm and all (the preset's even-out is IN what was
      // measured).
      expect(
        graphOf(measureArgs),
        '${graphOf(exportArgs)};[vout]nullsink',
      );
      expect(graphOf(measureArgs), contains('loudnorm'));
      // Without the preset, the plain measure has no loudnorm.
      final plainMeasure = builder.buildAudioMeasure(
        project: project,
        outputPath: '/out/measure.wav',
      );
      expect(graphOf(plainMeasure), isNot(contains('loudnorm')));
    });
  });
}
