// cutout_settings.dart — Person Cutout (wave 73): the
// user's background choice for a cutout, and every pure
// decision the bake makes from it — the frame rate the
// person's outline is read at, the size the outline is
// read at, the longest window the bake accepts, and what
// counts as "a person is in this frame".
//
// The feature, in one paragraph: the phone's own person
// segmentation (ML Kit, on-device — see
// engine/person_segmenter.dart) reads the person's outline
// frame by frame; ffmpeg then keeps the person and puts a
// NEW background behind them (engine/cutout_command.dart).
// Nothing is uploaded, no account or key is involved, and
// the choices and limits below are printed in the sheet
// before the bake starts — never discovered afterwards.
//
// The limits, stated plainly (the fence law: a cap is
// spoken, never silent):
//   * Only the clip's USED window (trimStart..trimEnd) is
//     baked, and a window longer than [cutoutMaxWindow]
//     is refused in words — the user trims first. The
//     bake's cost grows with the window, and an unbounded
//     bake would hold the phone hostage.
//   * The outline is read at [cutoutFrameRateFor] frames
//     per second — 10 for a window up to a minute, 5 past
//     that — and each read mask is then stretched over the
//     frames it covers. Fast movement can make edges
//     shimmer; that is the honest price of a bounded bake.
//   * Frames are read at up to [cutoutMaxReadWidth] wide
//     for the outline (the mask is soft by nature and is
//     scaled back to the full frame for the composite) —
//     the finished clip keeps the source's full size.

import 'background_settings.dart';

/// What goes behind the person in a finished cutout.
enum CutoutBackgroundKind {
  // The original background, heavily blurred: the person
  // stays sharp over a soft wash of their own scene.
  blur('Blurred background'),

  // One flat colour from the background swatches.
  colour('Solid colour'),

  // Another photo from the user's gallery, stretched to
  // cover the frame.
  image('Another photo');

  const CutoutBackgroundKind(this.label);

  /// The plain-words name the sheet's choices show.
  final String label;
}

/// The user's cutout choices, as the sheet collects them
/// and the bake reads them. A plain value: a cutout is a
/// one-shot bake (its result is a new clip), so — unlike
/// the Layout box — the choice is not stored anywhere.
class CutoutSettings {
  /// Which background goes behind the person.
  final CutoutBackgroundKind kind;

  /// The swatch used when [kind] is
  /// [CutoutBackgroundKind.colour] (the Background row's
  /// own set, so the two features speak one colour list).
  final BackgroundColour colour;

  /// The gallery photo used when [kind] is
  /// [CutoutBackgroundKind.image]: its full path, or null
  /// while none is picked (the sheet will not start a bake
  /// in that state — see [isComplete]).
  final String? imagePath;

  const CutoutSettings({
    this.kind = CutoutBackgroundKind.blur,
    this.colour = BackgroundColour.white,
    this.imagePath,
  });

  /// True when the choice is complete enough to bake: an
  /// image background needs its photo picked first.
  bool get isComplete =>
      kind != CutoutBackgroundKind.image ||
      (imagePath != null && imagePath!.isNotEmpty);

  /// Returns a copy with the given fields replaced.
  /// [clearImagePath] is the one way to REMOVE the picked
  /// photo (a plain copyWith cannot express "set to null").
  CutoutSettings copyWith({
    CutoutBackgroundKind? kind,
    BackgroundColour? colour,
    String? imagePath,
    bool clearImagePath = false,
  }) {
    return CutoutSettings(
      kind: kind ?? this.kind,
      colour: colour ?? this.colour,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
    );
  }
}

/// The longest used window a cutout bake accepts: three
/// minutes. Past this the sheet refuses in words and the
/// user trims the clip first (see the header).
const Duration cutoutMaxWindow = Duration(seconds: 180);

/// True when a used window of [window] may be baked: a
/// real span, no longer than [cutoutMaxWindow].
bool cutoutWindowAllowed(Duration window) =>
    window > Duration.zero && window <= cutoutMaxWindow;

/// The frame rate the person's outline is read at for a
/// window of [window]: 10 reads a second for a window up
/// to a minute, 5 past that (the longer bake halves its
/// reads to stay bounded — see the header).
int cutoutFrameRateFor(Duration window) =>
    window <= const Duration(seconds: 60) ? 10 : 5;

/// The widest frame the outline is read at: 720. A wider
/// source is scaled down for the reading and the mask is
/// scaled back up for the composite (see the header).
const int cutoutMaxReadWidth = 720;

/// The size a [sourceWidth] x [sourceHeight] frame is read
/// at for its outline: the source size itself when it is
/// already at or under [cutoutMaxReadWidth] wide, otherwise
/// scaled down to that width with the height following the
/// shape. Both sides come out EVEN (the frame encoder and
/// the mask writer both want even sizes), and never below
/// 2. An unknown source size (0) reads as 0 — the bake
/// refuses unknown sizes before it ever asks this.
({int width, int height}) cutoutReadSize(int sourceWidth, int sourceHeight) {
  // An unknown size reads as itself: the refusal for it
  // lives in the bake, not in this arithmetic.
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    return (width: sourceWidth, height: sourceHeight);
  }
  // Already narrow enough: the source size, pinned even.
  if (sourceWidth <= cutoutMaxReadWidth) {
    return (
      width: _even(sourceWidth),
      height: _even(sourceHeight),
    );
  }
  // Wider: the width pinned to the cap, the height scaled
  // by the same factor, both pinned even.
  final scale = cutoutMaxReadWidth / sourceWidth;
  return (
    width: cutoutMaxReadWidth,
    height: _even((sourceHeight * scale).round()),
  );
}

/// The even pin the frame sizes go through: sizes round
/// DOWN to the nearest even number, never below 2 (an odd
/// size would be refused by the encoders downstream).
int _even(int value) {
  final even = value - (value % 2);
  return even < 2 ? 2 : even;
}

/// The share of a frame's pixels that must read as person
/// for the frame to count as HOLDING a person: half of one
/// percent. Below it, the specks a segmenter sometimes
/// reports in an empty scene would count as a person and
/// punch a hole in a frame that has nobody in it.
const double cutoutPersonThreshold = 0.005;

/// True when a segmented frame whose person share is
/// [personFraction] (0.0–1.0) counts as holding a person.
bool maskCountsAsPerson(double personFraction) =>
    personFraction >= cutoutPersonThreshold;

/// What the bake does with one frame, decided from its
/// segmentation answer.
enum CutoutFrameAction {
  // A person is in the frame: the frame's own mask steers
  // the composite (the person kept, the rest replaced).
  useMask,

  // No person is in the frame (or its reading failed):
  // the ORIGINAL frame is kept whole — a full-person mask
  // — so the finished video shows the scene exactly as it
  // was for that moment, never a black hole or a frozen
  // smear of the neighbouring masks.
  keepOriginal,
}

/// The decision for one frame, from its person share:
/// [maskCountsAsPerson] is the whole rule.
CutoutFrameAction cutoutFrameAction(double personFraction) =>
    maskCountsAsPerson(personFraction)
        ? CutoutFrameAction.useMask
        : CutoutFrameAction.keepOriginal;

/// The outcome line a finished bake reports, built from
/// its frame counts — pure, so the words are unit-tested
/// exactly. [framesTotal] frames were read; in
/// [framesWithPerson] a person was found and cut out; in
/// the rest the original picture was kept (nobody there,
/// or a reading that failed — the bake's result carries
/// the two counts apart; this line speaks their sum,
/// because from the viewer's seat they are the same
/// thing: the scene as it was).
String cutoutOutcomeNote({
  required int framesTotal,
  required int framesWithPerson,
  required int framesKeptOriginal,
}) {
  // The made line's base: the new clip exists.
  final base = 'Person cutout made \u2014 a new clip was added '
      'after this one.';
  // Every frame held the person: nothing more to say.
  if (framesKeptOriginal <= 0) return base;
  // Some moments kept the original picture: say how many,
  // in the plainest words (a "moment" is one outline read).
  return '$base In $framesKeptOriginal of $framesTotal moments '
      'no person was seen, so the original picture was kept there.';
}
