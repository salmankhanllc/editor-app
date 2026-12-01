// sfx_catalogue_test.dart — unit tests for the built-in
// sound-effects catalogue and its pure command builder
// (wave 70): the catalogue's shape (every shelf stocked,
// unique ids, honest durations) and every effect's argument
// list (one lavfi input per source, the recipe graph, the
// 48 kHz stereo WAV tail). The recipes are also rendered for
// real in sfx_smoke_test.dart — these tests pin the ARGUMENTS
// so a recipe edit is a deliberate, reviewed change.

import 'package:editor/engine/sfx_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('the catalogue', () {
    test('holds twenty-five effects across the four shelves', () {
      // The count the library was built with.
      expect(sfxCatalogue.length, 25);
      // Every shelf is stocked.
      for (final category in SfxCategory.values) {
        expect(
          sfxInCategory(category).length,
          greaterThan(0),
          reason: '${category.label} must not be empty',
        );
      }
      // The shelf counts, as built: 5 transitions, 4 hits,
      // 10 fun, 6 alerts & reactions.
      expect(sfxInCategory(SfxCategory.transitions).length, 5);
      expect(sfxInCategory(SfxCategory.hits).length, 4);
      expect(sfxInCategory(SfxCategory.fun).length, 10);
      expect(sfxInCategory(SfxCategory.alerts).length, 6);
    });

    test('every effect id is unique and file-safe', () {
      // The ids seen so far.
      final seen = <String>{};
      for (final effect in sfxCatalogue) {
        // No two effects share an id (the render cache is
        // named by it).
        expect(seen.add(effect.id), isTrue, reason: effect.id);
        // The id is a safe file name on its own: lowercase
        // letters, digits and dashes only.
        expect(
          RegExp(r'^[a-z0-9-]+$').hasMatch(effect.id),
          isTrue,
          reason: effect.id,
        );
      }
    });

    test('every effect has a name and a positive duration', () {
      for (final effect in sfxCatalogue) {
        expect(effect.name, isNotEmpty, reason: effect.id);
        expect(
          effect.duration,
          greaterThan(Duration.zero),
          reason: effect.id,
        );
        // No built-in runs longer than two seconds — these
        // are accents, not tracks.
        expect(
          effect.duration,
          lessThanOrEqualTo(const Duration(seconds: 2)),
          reason: effect.id,
        );
      }
    });

    test('the named effects stand where the brief put them', () {
      // Finds one effect by id.
      SfxEffect byId(String id) =>
          sfxCatalogue.firstWhere((effect) => effect.id == id);
      expect(byId('whoosh').category, SfxCategory.transitions);
      expect(byId('impact-boom').category, SfxCategory.hits);
      expect(byId('coin').category, SfxCategory.fun);
      expect(byId('heartbeat').category, SfxCategory.alerts);
      expect(byId('whoosh').duration,
          const Duration(milliseconds: 700));
      expect(byId('bell-chime').duration,
          const Duration(milliseconds: 1800));
    });
  });

  group('buildSfxArgs', () {
    test('every effect builds the full render shape', () {
      for (final effect in sfxCatalogue) {
        // The arguments for a render into a known path.
        final args = buildSfxArgs(effect, '/tmp/out/${effect.id}.wav');
        // Overwrite first.
        expect(args.first, '-y', reason: effect.id);
        // One lavfi input per recipe source, in order.
        final inputIndexes = [
          for (var i = 0; i < args.length; i++)
            if (args[i] == '-i') i,
        ];
        expect(
          inputIndexes.length,
          effect.sources.length,
          reason: effect.id,
        );
        for (var s = 0; s < effect.sources.length; s++) {
          // Each input is a lavfi device read of the source.
          final at = inputIndexes[s];
          expect(args[at - 2], '-f', reason: effect.id);
          expect(args[at - 1], 'lavfi', reason: effect.id);
          expect(args[at + 1], effect.sources[s], reason: effect.id);
        }
        // The recipe graph follows the inputs, mapped once.
        final graphAt = args.indexOf('-filter_complex');
        expect(args[graphAt + 1], effect.graph, reason: effect.id);
        expect(args[graphAt + 2], '-map', reason: effect.id);
        expect(args[graphAt + 3], '[out]', reason: effect.id);
        // The output tail: 48 kHz stereo WAV at the path.
        expect(
          args.sublist(args.length - 7),
          [
            '-ar', '48000',
            '-ac', '2',
            '-c:a', 'pcm_s16le',
            '/tmp/out/${effect.id}.wav',
          ],
          reason: effect.id,
        );
      }
    });

    test('every source is generated at 48 kHz', () {
      for (final effect in sfxCatalogue) {
        for (final source in effect.sources) {
          expect(
            source.contains('48000'),
            isTrue,
            reason: '${effect.id}: $source',
          );
        }
      }
    });

    test('every graph produces exactly one [out] stream', () {
      for (final effect in sfxCatalogue) {
        // The graph's product label appears once, at its end.
        expect(
          '[out]'.allMatches(effect.graph).length,
          1,
          reason: effect.id,
        );
        expect(effect.graph.endsWith('[out]'), isTrue,
            reason: effect.id);
      }
    });

    test('the riser sweeps up and the reverse riser sweeps down', () {
      // The two risers, by id.
      final riser =
          sfxCatalogue.firstWhere((effect) => effect.id == 'riser');
      final reverse = sfxCatalogue
          .firstWhere((effect) => effect.id == 'reverse-riser');
      // The riser's phase climbs from 200 Hz; the reverse
      // riser's falls from 1200 Hz (the catalogue's integral
      // arithmetic, pinned).
      expect(riser.sources.single, contains('200*t+333.33*t*t'));
      expect(reverse.sources.single, contains('1200*t-333.33*t*t'));
    });

    test('the coin is two notes joined, the heartbeat is gated', () {
      // The coin, by id.
      final coin =
          sfxCatalogue.firstWhere((effect) => effect.id == 'coin');
      // Two sine notes, concatenated.
      expect(coin.sources.length, 2);
      expect(coin.graph, contains('concat=n=2:v=0:a=1'));
      // The heartbeat, by id.
      final heartbeat = sfxCatalogue
          .firstWhere((effect) => effect.id == 'heartbeat');
      // One low tone, gated into two thumps by its volume
      // expression.
      expect(heartbeat.sources.single, contains('frequency=55'));
      expect(heartbeat.graph, contains('between(t,0.28,0.42)'));
    });
  });
}
