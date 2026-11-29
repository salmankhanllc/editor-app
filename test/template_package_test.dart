// template_package_test.dart — the built-in look packages
// (shell wave): at least six of them, each one made only of
// choices the models already have, and seedProject laying the
// look over a defaults-seeded project without touching the parts
// that are the user's (their quality choice, their clips).

import 'package:editor/models/project.dart';
import 'package:editor/models/template_package.dart';
import 'package:editor/models/title_settings.dart';
import 'package:editor/models/transition.dart';
import 'package:editor/models/video_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('there are at least six built-in looks, all differently named',
      () {
    expect(templatePackages.length, greaterThanOrEqualTo(6));
    // No two looks share a name (the cards would be ambiguous).
    final names = [for (final p in templatePackages) p.name];
    expect(names.toSet().length, names.length);
    // The six looks the wave promised are all there.
    for (final expected in [
      'Cinematic Fade',
      'Warm Vlog',
      'Bright Clean',
      'Vintage Story',
      'Mono Drama',
      'Golden Pop',
    ]) {
      expect(names, contains(expected), reason: 'missing: $expected');
    }
  });

  test('every package\'s ingredients line names its real choices', () {
    for (final package in templatePackages) {
      // The line the card prints must contain the canvas shape,
      // the filter's label and the transition's label — a card
      // that lies about its look would fail here.
      expect(package.ingredientsLabel, contains(package.canvasLabel));
      expect(
        package.ingredientsLabel,
        contains(package.filterPreset.label),
      );
      expect(
        package.ingredientsLabel,
        contains(package.transition.label),
      );
      expect(
        package.ingredientsLabel,
        contains(package.titleStyle.label),
      );
    }
  });

  test('seedProject carries the look and keeps the base\'s quality',
      () {
    // A base seeded from a user's defaults: square canvas and
    // 720p quality, neither of which the look may silently keep
    // (canvas is the look's) or override (quality is the user's).
    final base = Project(
      clips: const [],
      canvas: CanvasPreset.square11,
      quality: ExportQuality.p720,
    );
    for (final package in templatePackages) {
      final seeded = package.seedProject(base);
      // The four look choices landed.
      expect(seeded.canvas, package.canvas, reason: package.name);
      expect(seeded.filter.preset, package.filterPreset,
          reason: package.name);
      expect(seeded.transition, package.transition,
          reason: package.name);
      expect(seeded.title.style, package.titleStyle,
          reason: package.name);
      // The user's quality survived, and no clips appeared.
      expect(seeded.quality, ExportQuality.p720, reason: package.name);
      expect(seeded.clips, isEmpty, reason: package.name);
    }
  });

  test('a seeded project round-trips through JSON with its look', () {
    // The shell saves the seeded project into the library at
    // once, so the look must survive the save format exactly.
    final package = templatePackages.firstWhere(
      (p) => p.name == 'Cinematic Fade',
    );
    final seeded = package.seedProject(Project.empty());
    final restored = Project.fromJson(seeded.toJson());
    expect(restored.canvas, CanvasPreset.landscape169);
    expect(restored.filter.preset, VideoFilterPreset.fade);
    expect(restored.transition, TransitionKind.dissolve);
    expect(restored.title.style, TitleStyle.solidBar);
  });
}
