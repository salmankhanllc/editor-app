// fact_card.dart — WAVE 88: the ANIMATED FACT CARD,
// the honest on-device version of the animated spec
// cards in sal's aircraft showcase samples. Those
// edits slide a card over the picture listing the
// machine's facts in rows, its numbers counting up.
// A phone app cannot know an aircraft's specs — but
// it DOES know real facts about the source video it
// just downloaded, and this card carries exactly
// those, never an invented one:
//
//   * the source video's own title (the card's
//     heading line, one line, ellipsised);
//   * its channel's name, when the caller knows it;
//   * its view count, when the extractor stated one
//     (the one number that COUNTS UP on the card);
//   * the source video's length;
//   * the downloaded file's frame size, from its
//     probe;
//   * where this moment stands in the source video
//     ("Moment at 04:32").
//
// A fact whose value is not known is OMITTED — the
// pool below only ever holds facts with values — and
// the card needs at least TWO facts (the heading
// counts as one) or it does not render at all: a card
// with a single fact on it is a label, not a card,
// and the Make Clips sheet says so plainly on the
// toggle instead (see ui/direct_clips_sheet.dart).
//
// This file is the card's pure heart: the pool, the
// number/clock formatting, the count-up curve, the
// timing window (when the card stands in the clip),
// the per-frame animation state, and the band's
// measurements. The drawing lives in the title
// renderer (engine/title_png.dart's renderFactCard
// Frame), the strip encode and the export wiring in
// the Direct Clips service and the command builder —
// each reads its numbers from here, so the card the
// tests measure is the card the phone draws.

import 'dart:math' as math;

/// One fact on the card: its row's label and the
/// value it rests at. A counting fact (the views)
/// also carries its raw target, so the frame state
/// can run the count up to exactly that number.
class FactCardFact {
  /// The row's label, in the card's small capitals
  /// ('VIEWS', 'VIDEO LENGTH', …).
  final String label;

  /// The value as it stands once the card settles:
  /// the number compactly formatted, the clock time,
  /// the frame size — the words the viewer finally
  /// reads.
  final String restText;

  /// The raw number a counting fact counts up to
  /// (the view count), or null for a fact that simply
  /// appears whole (a name, a length, a size).
  final int? countTo;

  const FactCardFact({
    required this.label,
    required this.restText,
    this.countTo,
  });

  @override
  bool operator ==(Object other) =>
      other is FactCardFact &&
      other.label == label &&
      other.restText == restText &&
      other.countTo == countTo;

  @override
  int get hashCode => Object.hash(label, restText, countTo);

  @override
  String toString() => 'FactCardFact($label: $restText)';
}

/// The card's whole content: the heading line (the
/// source video's own title, when it is known) and
/// the fact rows beneath it, in the order they stand
/// on the card. Built by [buildFactCardData] from the
/// facts in hand; a fact with no value never appears.
class FactCardData {
  /// The card's heading: the source video's own
  /// title, trimmed, or null when no title is known
  /// (the card then opens straight onto its rows).
  final String? titleLine;

  /// The fact rows, top to bottom: channel, views,
  /// video length, source size, moment place — the
  /// ones that hold values, in that standing order.
  final List<FactCardFact> rows;

  const FactCardData({required this.titleLine, required this.rows});

  /// How many facts the card carries: the heading
  /// counts as one (it IS one of the pool's facts),
  /// plus one per row.
  int get factCount => (titleLine == null ? 0 : 1) + rows.length;

  /// True when the card may render: at least two
  /// facts (see the file header). The sheet's toggle
  /// and the render both stand on this one answer.
  bool get canRender => factCount >= 2;
}

/// Builds the card's content from the facts in hand.
/// Every parameter is nullable/empty-able on purpose:
/// a fact the caller cannot state is passed as its
/// unknown shape (null, an empty string, a zero
/// length, a zero size) and simply leaves its row
/// off the card. [momentStart] is the moment's place
/// in the SOURCE video (not in the clip): the one
/// fact every moment always holds.
FactCardData buildFactCardData({
  required String? title,
  required String? author,
  required int? viewCount,
  required Duration? sourceDuration,
  required int sourceWidth,
  required int sourceHeight,
  required Duration? momentStart,
}) {
  // The heading: the video's own title, when it
  // names one (a whitespace-only title names none).
  final heading = (title ?? '').trim();
  // The rows, in their standing order — each added
  // only when its fact holds a value.
  final rows = <FactCardFact>[];
  // The channel, when the caller knows it.
  final channel = (author ?? '').trim();
  if (channel.isNotEmpty) {
    rows.add(FactCardFact(label: 'CHANNEL', restText: channel));
  }
  // The views, when the extractor stated a count
  // (its unstated shape never reaches here — the
  // payload mapping already turns it into null). The
  // card's one counting fact: it runs up to this
  // number while the card settles.
  if (viewCount != null && viewCount >= 0) {
    rows.add(FactCardFact(
      label: 'VIEWS',
      restText: formatFactCount(viewCount),
      countTo: viewCount,
    ));
  }
  // The source video's length, when it has one.
  if (sourceDuration != null && sourceDuration > Duration.zero) {
    rows.add(FactCardFact(
      label: 'VIDEO LENGTH',
      restText: formatFactClock(sourceDuration),
    ));
  }
  // The downloaded file's frame size, when the
  // probe stated one.
  if (sourceWidth > 0 && sourceHeight > 0) {
    rows.add(FactCardFact(
      label: 'SOURCE SIZE',
      restText: '$sourceWidth × $sourceHeight',
    ));
  }
  // The moment's place in the source video: every
  // moment holds one, so this row stands whenever
  // the caller hands the start in.
  if (momentStart != null && momentStart >= Duration.zero) {
    rows.add(FactCardFact(
      label: 'MOMENT AT',
      restText: formatFactClock(momentStart),
    ));
  }
  return FactCardData(
    titleLine: heading.isEmpty ? null : heading,
    rows: rows,
  );
}

/// A count in compact words: 950 stays "950", 12,300
/// becomes "12.3K", 3,400,000 becomes "3.4M" — the
/// shape channel pages themselves use, at one decimal
/// where it earns it. (The channel screen prints its
/// rows with its own copy of this shape — ui/
/// channel_screen.dart's formatCompactCount; the two
/// must never disagree about a number's words, so
/// this one mirrors it exactly.)
String formatFactCount(int count) {
  if (count < 1000) return '$count';
  if (count < 1000000) {
    // Thousands: one decimal under 100K would pretend
    // to a precision the rounding does not have at
    // 100K+, so the decimal stands only below 100K.
    final k = count / 1000;
    return k < 100
        ? '${k.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}K'
        : '${k.round()}K';
  }
  final m = count / 1000000;
  return '${m.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}M';
}

/// A length or a place in the video, as a clock:
/// "04:32" under the hour, "1:02:03" past it — the
/// shape a viewer's own player shows.
String formatFactClock(Duration d) {
  // Whole seconds (a clock never shows a fraction).
  final total = d.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  // Two-digit padding for the small fields.
  String two(int v) => v.toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}

/// The counting fact's value part-way through its
/// count: an ease-out run from 0 to [target] over
/// [progress] 0–1 — fast off the mark, settling onto
/// the number. Monotonic by construction (the easing
/// never runs backwards), 0 at the start, and EXACTLY
/// [target] once the progress completes: the card
/// must land on the video's real count, never a
/// rounding of it.
int factCountUpValue({required int target, required double progress}) {
  if (progress <= 0) return 0;
  if (progress >= 1) return target;
  // Ease-out cubic: 1 − (1−p)³.
  final eased = 1 - math.pow(1 - progress, 3).toDouble();
  return (target * eased).round();
}

/// How long the card stands when nothing shortens
/// it: long enough for the rows to land and the
/// count to settle and be read, short enough that
/// the clip's own action owns the rest.
const double factCardSeconds = 4.5;

/// The shortest clip the card will stand in at all:
/// under this there is no room for a card AND the
/// clip it describes, so the card honestly skips
/// (see [factCardWindow]).
const double factCardMinClipSeconds = 6.0;

/// The shortest LIFE a (possibly shortened) card may
/// be given: fade in, the count, and a breath of hold
/// must fit inside it, or the card skips instead of
/// flashing past unread.
const double factCardMinLifeSeconds = 2.0;

/// The second the card starts in an ordinary clip:
/// after the opening title has had its first moment,
/// clear of the first captions.
const double factCardBaseStartSeconds = 2.5;

/// The second the card starts when the clip's title
/// is a five-second HOOK (the Punch and Impact
/// styles): the hook owns the opening five seconds
/// outright, so the card waits for it to leave —
/// the card never overlaps the hook title's stand.
const double factCardHookStartSeconds = 5.0;

/// The card's window in a clip [clipSeconds] long,
/// or null when the card honestly skips. The rules:
///
///   * a clip under [factCardMinClipSeconds] never
///     carries a card;
///   * the start is [factCardBaseStartSeconds], but
///     never before the opening TITLE CARD has left
///     (a Showcase clip's card ends at
///     [titleCardEndSeconds] — the max of the two
///     rules, so the two cards never share the
///     frame), and never inside a hook title's five
///     seconds ([hookTitle] — the Punch/Impact
///     shape);
///   * the card then stands for [factCardSeconds],
///     shortened to end with the clip when the clip
///     ends sooner — and when even the shortened
///     life falls under [factCardMinLifeSeconds],
///     the card skips rather than flash past.
///
/// [clipSeconds] is the length of the clip THE
/// VIEWER SEES: when Cut the Pauses stands, the
/// caller hands the TIGHTENED length, so the window
/// is computed in the remapped timeline the card
/// will actually stand in (the wave 87 rule — the
/// card describes the tightened clip).
///
/// [extraStartSeconds] (wave 89) is a further shift
/// of the whole window: a Hook Teaser clip opens
/// with the moment's peak, and the moment itself —
/// the thing the card describes — only starts when
/// the teaser ends, so the caller hands the teaser
/// length and every rule above is measured from
/// there. The default 0 keeps every wave 88 window
/// exactly as it was.
({double start, double end})? factCardWindow({
  required double clipSeconds,
  required bool hookTitle,
  required double titleCardEndSeconds,
  double extraStartSeconds = 0,
}) {
  // Too short for a card at all.
  if (clipSeconds < factCardMinClipSeconds) return null;
  // The start: the base second, pushed past the
  // title card's end and past a hook title's stand
  // (see the rules above), then shifted by the
  // caller's extra start (the Hook Teaser's length —
  // the window stands over the moment, never over
  // the teaser in front of it).
  var start = factCardBaseStartSeconds;
  if (titleCardEndSeconds > start) start = titleCardEndSeconds;
  if (hookTitle && factCardHookStartSeconds > start) {
    start = factCardHookStartSeconds;
  }
  start += extraStartSeconds;
  // The end: the full stand, or the clip's own end
  // when that comes first.
  final end = math.min(start + factCardSeconds, clipSeconds);
  // A life too short to read is no card at all.
  if (end - start < factCardMinLifeSeconds) return null;
  return (start: start, end: end);
}

/// The card's measurements at a band [width] wide:
/// every number the drawing (engine/title_png.dart)
/// and the placement (the Direct Clips service) read,
/// scaled from the width so the card keeps its shape
/// at any canvas. The band is as wide as the export
/// frame and exactly as tall as the card plus the
/// room its entrance slide needs — band-sized, like
/// the caption strip (the wave 83 discipline: the
/// export overlays ONE small strip, never a
/// full-canvas animation).
class FactCardMetrics {
  /// The band's width (the export frame's width).
  final int width;

  const FactCardMetrics(this.width);

  /// The card panel's left edge inside the band: a
  /// margin of 6% of the width at each side.
  double get marginX => width * 0.06;

  /// The panel's width: the band less its margins.
  double get panelWidth => width - marginX * 2;

  /// The panel's inside padding, across and down.
  double get padX => width * 0.032;
  double get padTop => width * 0.024;
  double get padBottom => width * 0.024;

  /// The accent rule over the heading: its size.
  double get ruleWidth => width * 0.06;
  double get ruleHeight => math.max(4.0, width * 0.0065);

  /// The heading's type size, and the gaps around it.
  double get titleSize => width * 0.0426;
  double get gapAfterRule => width * 0.013;
  double get gapAfterTitle => width * 0.015;

  /// The heading line's allowed height: the type at
  /// a 1.3 line — the estimate the band's height is
  /// sized by (the drawing lays the real line out
  /// inside it, with a breath to spare).
  double get titleLineHeight => titleSize * 1.3;

  /// One fact row's height, and its two type sizes
  /// (the label's small capitals, the value's bold).
  double get rowHeight => width * 0.0537;
  double get labelSize => width * 0.025;
  double get valueSize => width * 0.0352;

  /// The room the entrance slide needs inside the
  /// band: the card starts this far BELOW its
  /// resting place and rises into it, so the band
  /// must hold the panel plus this travel.
  double get slideRoom => width * 0.0222;

  /// The panel's height for a card with [rowCount]
  /// rows and (when [hasTitle]) its heading block.
  double panelHeight({required int rowCount, required bool hasTitle}) {
    // The fixed frame: the two paddings.
    var height = padTop + padBottom;
    // The heading block: rule, gap, the title line,
    // gap (see the drawing's order).
    if (hasTitle) {
      height += ruleHeight + gapAfterRule + titleLineHeight + gapAfterTitle;
    }
    // The rows.
    height += rowHeight * rowCount;
    return height;
  }

  /// The whole band's height: the panel plus the
  /// slide's travel room beneath its resting place
  /// (the card starts lowered by that much and
  /// rises to the band's top — see [slideRoom]).
  double bandHeight({required int rowCount, required bool hasTitle}) =>
      slideRoom +
      panelHeight(rowCount: rowCount, hasTitle: hasTitle);
}

/// The card's entrance length: the fade-and-rise
/// that opens its life (and, mirrored, the fade
/// that closes it).
const double factCardFadeSeconds = 0.4;

/// When row [index] appears: the rows land one
/// after another once the card is mostly in — the
/// first at 0.35 s, each next a beat later.
double factCardRowAppearSeconds(int index) => 0.35 + index * 0.18;

/// How long a row's own fade-in takes once its
/// moment comes.
const double factCardRowFadeSeconds = 0.15;

/// How long a counting fact's count runs once its
/// row has appeared: a full second of climb, then
/// the number stands at its true value.
const double factCardCountSeconds = 1.0;

/// One row's drawn state at one instant of the
/// card's life: whether it stands yet is the list's
/// own business (a row that has not appeared is
/// simply absent from [FactCardFrameState.rows]).
class FactCardRowState {
  /// The row's place in the card's row list: the
  /// drawing stands it at that row's height, so a
  /// row that appears late never pulls the rows
  /// above it down.
  final int index;

  /// The fact this row draws.
  final FactCardFact fact;

  /// How solid the row stands, 0–1 (its own fade-in,
  /// before the card's whole fade is applied).
  final double opacity;

  /// The value's words at this instant: a counting
  /// fact's running compact number, any other fact's
  /// resting words.
  final String valueText;

  const FactCardRowState({
    required this.index,
    required this.fact,
    required this.opacity,
    required this.valueText,
  });
}

/// The card's whole drawn state at one instant [t]
/// of its life: the card's own solidity and rise,
/// and the rows standing at that instant. The strip
/// encode draws one of these per frame (at the
/// strip's ten frames a second) through the title
/// renderer's fact-card hand.
class FactCardFrameState {
  /// The card's solidity, 0–1: the entrance fade
  /// rising, the full stand, the closing fade.
  final double opacity;

  /// How far down the card still sits, in pixels at
  /// the band's own width: the full slide room at
  /// the first instant, zero once it has risen into
  /// place (it does not slide back out — the close
  /// is a fade alone).
  final double yShiftPx;

  /// The rows standing at this instant, in order —
  /// only the ones whose moment has come.
  final List<FactCardRowState> rows;

  const FactCardFrameState({
    required this.opacity,
    required this.yShiftPx,
    required this.rows,
  });
}

/// The card's state at [t] seconds into a life
/// [lifeSeconds] long, drawn at band width [width]
/// (the width only scales the slide's travel — see
/// [FactCardMetrics.slideRoom]). Pure: the strip
/// encode and the tests read the same states.
FactCardFrameState factCardFrameAt(
  FactCardData data,
  double t, {
  required double lifeSeconds,
  required int width,
}) {
  // The entrance's progress (and the closing fade's
  // mirror): the card fades in over the first
  // [factCardFadeSeconds], stands solid, and fades
  // out over the last.
  final fadeIn = (t / factCardFadeSeconds).clamp(0.0, 1.0);
  final fadeOut =
      ((lifeSeconds - t) / factCardFadeSeconds).clamp(0.0, 1.0);
  final opacity = math.min(fadeIn, fadeOut);
  // The rise: an ease-out climb over the entrance —
  // the card starts a slide-room down and settles
  // into its place as it fades in.
  final rise = 1 - math.pow(1 - fadeIn, 3).toDouble();
  final yShiftPx = (1 - rise) * FactCardMetrics(width).slideRoom;
  // The rows standing at this instant, each with its
  // own fade and (for a counting fact) its running
  // number.
  final rows = <FactCardRowState>[];
  for (var i = 0; i < data.rows.length; i++) {
    final fact = data.rows[i];
    // This row's moment (see factCardRowAppearSeconds).
    final appear = factCardRowAppearSeconds(i);
    if (t < appear) continue;
    // Its fade-in, from its moment.
    final rowOpacity =
        ((t - appear) / factCardRowFadeSeconds).clamp(0.0, 1.0);
    // Its words: a counting fact counts up from its
    // row's moment over [factCardCountSeconds]; any
    // other fact simply stands at its resting words.
    final String valueText;
    final target = fact.countTo;
    if (target != null) {
      final progress =
          ((t - appear) / factCardCountSeconds).clamp(0.0, 1.0);
      valueText = formatFactCount(
        factCountUpValue(target: target, progress: progress),
      );
    } else {
      valueText = fact.restText;
    }
    rows.add(FactCardRowState(
      index: i,
      fact: fact,
      opacity: rowOpacity,
      valueText: valueText,
    ));
  }
  return FactCardFrameState(
    opacity: opacity,
    yShiftPx: yShiftPx,
    rows: rows,
  );
}
