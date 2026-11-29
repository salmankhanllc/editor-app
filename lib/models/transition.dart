// transition.dart — the project's transition: how one clip melts into
// the next at every join of the exported video.
//
// The choice is PROJECT-wide (one kind, applied at every join — the way
// a beginner expects a "transition" button to behave) and it lives on
// the Project value, so changing it is an ordinary undoable edit. This
// file only DESCRIBES the choice; the command builder turns it into
// the xfade/acrossfade filter graph.
//
// The xfade names below are the exact transition names ffmpeg's xfade
// filter accepts (verified against the real ffmpeg 8.x binary).

// How long a transition tries to last, in seconds. The builder may
// shorten it for very short clips (a transition can never eat more
// than half of the shortest clip), and drops transitions entirely
// when even that shortened length would fall under 0.1s.
const double transitionDurationSeconds = 0.5;

// The named transition kinds the Transition tool offers.
enum TransitionKind {
  // A hard cut — clips join exactly as they always have.
  none('None', ''),

  // A classic cross-dissolve: the old clip fades out while the new
  // one fades in over it.
  dissolve('Dissolve', 'fade'),

  // The picture dips through black between clips.
  fadeBlack('Fade Black', 'fadeblack'),

  // The new clip slides in from the right, pushing the old one out.
  slideLeft('Slide Left', 'slideleft'),

  // The new clip wipes over the old one from the right.
  wipeLeft('Wipe Left', 'wipeleft'),

  // The new clip wipes over the old one from the left.
  wipeRight('Wipe Right', 'wiperight'),

  // The new clip slides in from the left, pushing the old one out.
  slideRight('Slide Right', 'slideright'),

  // The new clip opens inside a growing circle over the old one.
  circleOpen('Circle Open', 'circleopen'),

  // The picture dips through white between clips.
  fadeWhite('Fade White', 'fadewhite'),

  // The picture breaks into big blocks and re-forms as the new clip.
  pixelize('Pixelize', 'pixelize'),

  // The old clip shrinks away inside a closing circle, revealing
  // the new one — the mirror of Circle Open.
  circleClose('Circle Close', 'circleclose'),

  // The new clip wipes over the old one from the bottom.
  wipeUp('Wipe Up', 'wipeup'),

  // The new clip slides in from the top, pushing the old one down.
  slideDown('Slide Down', 'slidedown'),

  // The old clip zooms in and gives way to the new one.
  zoomIn('Zoom In', 'zoomin');

  // Enums with fields need a const constructor.
  const TransitionKind(this.label, this.xfadeName);

  // The name shown on the choice chip in the Transition panel.
  final String label;

  // The transition name ffmpeg's xfade filter expects ('' for none,
  // which never reaches the filter graph).
  final String xfadeName;
}
