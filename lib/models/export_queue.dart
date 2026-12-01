// export_queue.dart — the EXPORT QUEUE (v2.2.0 wave 36): line
// up several exports in the Export panel and run them one
// after another, each rendered through the SAME path a single
// export of its preset takes (the panel's main export — no
// second engine), each saved to the Gallery under its own
// name.
//
// A job names a PRESET, not a project snapshot: the run
// renders the project as it stands when the run starts, once
// per job, through that job's preset deltas. Queueing the
// same preset twice is allowed — a creator may want the same
// render twice (or queued it twice by habit) — and the name
// claiming below keeps the two files tellable apart.
//
// SESSION-ONLY, ON PURPOSE: the queue lives in the editor
// screen's state and is never written into the project. A
// queue is a plan for the next few minutes ("render these
// next"), not part of the work itself — a project must stay a
// clean, portable document (it travels in wave-15 packages)
// without carrying a half-finished render plan, and a queue
// left over from last week would only confuse. Closing the
// editor clears it, exactly like the panel's other session
// state (the selected preset, the sound check's levels).

// One queued export: an identity (the panel's rows and the
// run's bookkeeping match on it), the preset it renders
// through (null = the plain project export, no preset), and
// the label its row and the run's progress line speak.
// Immutable, like every model in this app.
class ExportJob {
  // The job's identity within its queue: minted when the job
  // is added, never reused by another job in the same queue.
  final String id;

  // The id of the preset this job renders through (a built-in
  // or one of the user's own), or null for the plain export.
  // The preset is looked up again when the job RUNS — a
  // preset deleted after queueing renders plain, its deltas
  // gone with it, rather than failing the whole run.
  final String? presetId;

  // The job's name in plain words (the preset's name, or
  // "Plain export"): its queue row and the run's progress
  // line ("Exporting 2 of 3 — …") both speak it.
  final String label;

  const ExportJob({
    required this.id,
    required this.presetId,
    required this.label,
  });
}

// The queue itself: an ordered list of jobs with a small cap.
// Six is plenty for one sitting (a creator's platforms rarely
// exceed that) and keeps a run from becoming an unattended
// hour of rendering on a phone battery; the panel disables
// its Add button at the cap rather than refusing silently.
class ExportQueue {
  // The most jobs one queue may hold.
  static const int cap = 6;

  // The jobs, in the order they will run.
  final List<ExportJob> _jobs = [];

  // The jobs in run order, as an unmodifiable view — callers
  // change the queue only through add / remove / clear.
  List<ExportJob> get jobs => List<ExportJob>.unmodifiable(_jobs);

  // How many jobs are lined up.
  int get length => _jobs.length;

  // True when nothing is lined up.
  bool get isEmpty => _jobs.isEmpty;

  // True when the cap is reached and Add must refuse.
  bool get isFull => _jobs.length >= cap;

  // Lines [job] up at the end of the queue. Returns false —
  // and changes nothing — when the queue is already full.
  // The same preset may be added any number of times: jobs
  // are told apart by their ids, never by their presets.
  bool add(ExportJob job) {
    if (isFull) return false;
    _jobs.add(job);
    return true;
  }

  // Takes the job with [id] out of the queue (a finished job
  // leaving the run, or the user tapping a row's ✕). Returns
  // false when no job carries that id.
  bool remove(String id) {
    final index = _jobs.indexWhere((job) => job.id == id);
    if (index < 0) return false;
    _jobs.removeAt(index);
    return true;
  }

  // Empties the queue (a finished run clearing its successes
  // one by one uses remove; this is for completeness).
  void clear() => _jobs.clear();
}

// The name one export is saved under, made unique WITHIN one
// queue run: the first claim of a name keeps it as-is, the
// second claim of the same name gets " (2)" before its
// extension, the third " (3)", and so on. Two jobs through
// the same preset in one run would otherwise render the same
// pattern name in the same minute and land in the Gallery
// wearing one name — the dated single-export names never
// collide because a person taps Export once at a time, but a
// queue runs back to back.
//
// Only the RUN's claims are counted: the counter is created
// when a run starts and dies with it, so a later single
// export (or a later run) starts from the plain name again.
String suffixedExportName(String name, int occurrence) {
  // The first claim wears the name untouched.
  if (occurrence <= 1) return name;
  // The suffix goes before the final extension
  // ("My_Video.mp4" → "My_Video (2).mp4"); a name with no
  // extension takes it on the end.
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($occurrence)';
  return '${name.substring(0, dot)} ($occurrence)${name.substring(dot)}';
}

// Counts the display names claimed during ONE queue run and
// hands each claim its unique form (see suffixedExportName).
// Pure and in-memory: the run creates one, claims each job's
// name through it in run order, and lets it go at the end.
class ExportNameClaims {
  // How many times each name has been claimed so far.
  final Map<String, int> _claims = {};

  // Claims [name] for the next job in the run: the name
  // itself the first time, its " (n)" form after that.
  String claim(String name) {
    // This name's occurrence number within the run.
    final occurrence = (_claims[name] ?? 0) + 1;
    _claims[name] = occurrence;
    return suffixedExportName(name, occurrence);
  }
}
