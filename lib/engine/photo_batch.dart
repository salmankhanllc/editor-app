// photo_batch.dart — BATCH PHOTOS (v2.2.0 wave 42): apply the
// photo editor's CURRENT edit to MANY photos in one go. The user
// picks a handful of photos; each one is rendered with the very
// edit the preview is showing — the base photo swapped, every
// setting kept — and saved into the Gallery's Pictures/Editor
// album under the photo's OWN name plus " (Editor)".
//
// The runner here is deliberately seam-driven, like every engine
// piece in this app: it is handed two functions — render one
// edit to a finished photo file, and save one finished file to
// the Gallery under a name — and it owns everything else: the
// order, the cap, the per-photo edit composition, the Gallery
// naming (and its collision suffixes), the progress calls, the
// cancel checks and the final tally. The screen wires the seams
// to the photo editor's own render core (the same one the single
// Save runs — no second engine) and to MediaSaver; tests wire
// them to fakes and prove the bookkeeping without a render.
//
// HONESTY RULES (the app's standing habits):
//  * One photo's failure never stops the batch: it is recorded
//    BY NAME and the run moves on to the next photo.
//  * Cancel stops BETWEEN photos: the photo already rendering
//    finishes (and is saved); the rest are never started.
//  * The batch NEVER touches the remembered photo edit
//    (storage/photo_store.dart): the single-photo session the
//    user returns to is exactly the one they left. The runner
//    has no store to touch — that is by construction, not by
//    care.

import '../models/export_queue.dart' show ExportNameClaims;
import '../models/photo_edit.dart';

// The most photos one batch takes. Twenty finished photos is a
// generous sitting (a day's shoot, graded alike); past it the
// user runs a second batch — and a runaway pick (a whole camera
// roll by accident) can never set the phone rendering for an
// hour. Picks past the cap are trimmed, and the trim is PRINTED
// (see photoBatchTrimmedLine), never silent.
const int photoBatchCap = 20;

// The printed line when more photos were picked than one batch
// takes: the first [photoBatchCap] are worked on, the rest are
// left for another batch — said plainly, in these words.
const String photoBatchTrimmedLine =
    'Only the first 20 photos were taken.';

// One photo the batch will work on: where it lives, and its
// size in pixels as the apps show it (measured by the screen
// when the pick lands — the canvas maths needs it; 0 means
// "unknown", in which case the render keeps the photo's own
// shape rather than guessing a crop, exactly like a resumed
// save with no size read).
class PhotoBatchTarget {
  // Full path of the photo file on the device.
  final String path;

  // The photo's displayed size (0 = unknown).
  final int width;
  final int height;

  const PhotoBatchTarget({
    required this.path,
    this.width = 0,
    this.height = 0,
  });

  // The photo's plain file name (the last path segment, on
  // either separator — Android '/', Windows '\'): how the
  // batch's lines and the failure summary speak of it.
  String get fileName => path.replaceAll('\\', '/').split('/').last;
}

// The Gallery name one batch photo is saved under: the source
// photo's own name, its ending replaced by the save format's
// (the finished photo IS that format — the Android side files
// it by the ending), with " (Editor)" before it:
// "IMG_2041.jpg" → "IMG_2041 (Editor).jpg", and the same photo
// saved as a PNG → "IMG_2041 (Editor).png". Collisions between
// batch photos (two folders, one name) are suffixed by the
// run's name claims — see PhotoBatchRunner.
String photoBatchGalleryName(String sourcePath, PhotoSaveFormat format) {
  // The photo's plain file name, separators normalised.
  final name = sourcePath.replaceAll('\\', '/').split('/').last;
  // The name without its ending (a dot that starts the name —
  // a hidden file — is part of the name, not an ending).
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  // The batch name: the photo's own base, the mark, the
  // finished format's ending.
  return '$base (Editor).${format.extension}';
}

// A batch render failure with the render's own plain words in
// [message] (the MediaSaveException habit): toString() returns
// just the message, so a recorded item never wears "Exception:"
// noise. The screen's batch seam throws it when the shared
// render core reports a failed render, so the item the runner
// records carries ffmpeg's real words.
class PhotoBatchRenderException implements Exception {
  // The real reason, exactly as the render reported it.
  final String message;

  const PhotoBatchRenderException(this.message);

  @override
  String toString() => message;
}

// Renders ONE edit into a finished photo file and answers the
// file's path. Throws with the real reason when the render
// fails — the runner records the photo as not done and moves
// on; the reason itself is the caller's to log, the summary
// names photos, not errors.
typedef PhotoBatchRenderOne = Future<String> Function(PhotoEdit edit);

// Saves ONE finished photo file into the Gallery under
// [displayName]. Throws with the real reason when the save
// fails (the photo then counts as not done, like a failed
// render).
typedef PhotoBatchSaveOne = Future<void> Function(
  String outputPath,
  String displayName,
);

// One photo's outcome in a batch: the target it was, the
// Gallery name it was saved under (null when it was not saved),
// and the failure's real reason (null when it was saved —
// exactly one of the two is ever set).
class PhotoBatchItem {
  // The photo this outcome belongs to.
  final PhotoBatchTarget target;

  // The Gallery name the finished photo was saved under.
  final String? galleryName;

  // Why this photo could not be done (the render's or the
  // Gallery save's real words). Null = it was saved.
  final String? error;

  const PhotoBatchItem({
    required this.target,
    this.galleryName,
    this.error,
  });

  // True when the photo was rendered and saved.
  bool get saved => error == null;
}

// The whole run's tally: every photo that was STARTED, in the
// order it was worked on (a cancelled run simply has fewer),
// whether the run was stopped early, and how many picks the cap
// trimmed away before the run began.
class PhotoBatchSummary {
  // The per-photo outcomes, in run order.
  final List<PhotoBatchItem> items;

  // True when the user cancelled and the run stopped between
  // photos (everything listed was finished; the rest of the
  // picks were never started).
  final bool cancelled;

  // How many picked photos the cap left out of this run
  // (0 when the pick fit).
  final int trimmedCount;

  const PhotoBatchSummary({
    required this.items,
    required this.cancelled,
    required this.trimmedCount,
  });

  // How many photos were saved.
  int get savedCount => items.where((item) => item.saved).length;

  // The names of the photos that could not be done, in run
  // order — the summary line speaks these.
  List<String> get failedNames => [
        for (final item in items)
          if (!item.saved) item.target.fileName,
      ];

  // The run's final line, in plain words:
  //   "Done — 5 saved."
  //   "Done — 4 saved, 1 could not be done: IMG_2.jpg."
  //   "Done — 0 saved, 5 could not be done: a.jpg, b.jpg,
  //    c.jpg and 2 more."
  //   "Stopped — 2 saved." (a cancelled run: how many were
  //    saved before it stopped, failures named the same way.)
  // At most three failures are named; the rest are counted.
  String get summaryLine {
    // The opening: a finished run vs a stopped one.
    final head = cancelled ? 'Stopped' : 'Done';
    // The saved count always speaks.
    var line = '$head — $savedCount saved';
    // The failures, when there were any.
    final failed = failedNames;
    if (failed.isNotEmpty) {
      // Up to three names, then the rest as a count.
      final named = failed.take(3).join(', ');
      final rest =
          failed.length > 3 ? ' and ${failed.length - 3} more' : '';
      line = '$line, ${failed.length} could not be done: $named$rest';
    }
    return '$line.';
  }
}

// Runs a batch: renders [baseEdit] onto each of [targets], in
// order, saving each finished photo to the Gallery, until the
// photos run out or a cancel lands. See the file header for the
// rules; the seams are the constructor's two functions.
class PhotoBatchRunner {
  // Renders one edit to a finished photo file (the screen's
  // render core in production, a fake in tests).
  final PhotoBatchRenderOne renderOne;

  // Saves one finished photo file to the Gallery under a name
  // (MediaSaver in production, a fake in tests).
  final PhotoBatchSaveOne saveOne;

  const PhotoBatchRunner({required this.renderOne, required this.saveOne});

  // The batch edit for one target: [baseEdit] with ONLY the
  // base photo swapped — path and size. Everything else rides
  // exactly as the preview shows it: the look (a LUT grade
  // applies from its stored path as usual), the double
  // exposure's second photo and the sticker photo STAY — they
  // are part of the look, not of the photo being replaced (the
  // wave-38 Replay rule, for many photos at once).
  static PhotoEdit editFor(PhotoEdit baseEdit, PhotoBatchTarget target) {
    return baseEdit.copyWith(
      sourcePath: target.path,
      sourceWidth: target.width,
      sourceHeight: target.height,
    );
  }

  // Runs the batch and answers its tally. [onProgress] is
  // called as each photo STARTS — (1, total) for the first —
  // so the screen can speak "Photo 2 of 5…" while it renders.
  // [shouldCancel] is asked before each photo starts; a true
  // answer stops the run there (the photo already rendering
  // has finished by then — checks happen between photos).
  Future<PhotoBatchSummary> run({
    required PhotoEdit baseEdit,
    required List<PhotoBatchTarget> targets,
    void Function(int current, int total)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    // The cap: only the first [photoBatchCap] picks are worked
    // on; the rest are counted for the printed trim line.
    final trimmedCount =
        targets.length > photoBatchCap ? targets.length - photoBatchCap : 0;
    final work = targets.take(photoBatchCap).toList();
    // The run's Gallery name claims: the first photo to claim
    // a name keeps it; a later photo whose own name maps to the
    // same Gallery name (a same-named photo from another
    // folder, or a .jpg and a .png that finish alike) gets
    // " (2)", " (3)" — the export queue's claim habit.
    final claims = ExportNameClaims();
    // The outcomes, in run order.
    final items = <PhotoBatchItem>[];
    // Set when a cancel lands between photos.
    var cancelled = false;
    for (var i = 0; i < work.length; i++) {
      // Cancel is asked BETWEEN photos: a photo already
      // rendering finishes and is saved; the run then stops
      // before the next one starts.
      if (shouldCancel?.call() ?? false) {
        cancelled = true;
        break;
      }
      // The photo now being worked on.
      final target = work[i];
      // Progress speaks as the photo STARTS (1-based).
      onProgress?.call(i + 1, work.length);
      // This photo's Gallery name, claimed before the work so
      // the run's naming order is the run order whatever
      // happens.
      final galleryName = claims.claim(
        photoBatchGalleryName(target.path, baseEdit.saveFormat),
      );
      try {
        // Render this photo with the batch edit, then deliver
        // it to the Gallery under its claimed name.
        final outputPath = await renderOne(editFor(baseEdit, target));
        await saveOne(outputPath, galleryName);
        items.add(PhotoBatchItem(target: target, galleryName: galleryName));
      } catch (e) {
        // This photo could not be done — the real reason is
        // kept on the item; the batch CONTINUES with the next
        // photo (one bad photo never blocks the rest).
        items.add(PhotoBatchItem(target: target, error: '$e'));
      }
    }
    // The tally: what was done, whether it stopped early, and
    // what the cap trimmed.
    return PhotoBatchSummary(
      items: items,
      cancelled: cancelled,
      trimmedCount: trimmedCount,
    );
  }
}
