// project_files_check.dart — the open-time missing-files check
// (wave 44): when a project opens in the editor, every file the
// project points at is looked for on the phone, and the ones
// that are gone are NAMED up front — never silently swapped,
// never quietly dropped (the app's standing fence: a missing
// part is named, exactly as the wave-15 package import names
// the media a package did not hold, and the wave-39 sticker
// check names a sticker photo that has left the phone).
//
// This file is the pure half of that check: given a Project it
// lists the files the project references, in one stable order,
// each with the friendly label the notice speaks ("Clip 3",
// "Music", …), and — handed an existence test — filters that
// list down to the files that are not there. It changes
// NOTHING: the project value is only read, and what an export
// does about a missing file stays exactly what each feature
// already does (the music step skips a gone file, the overlay
// and logo steps export without their picture, …). The check
// only makes the gap visible BEFORE the export, at the moment
// the user can still do something about it.
//
// What counts as a reference is what THIS project uses — its
// own picks, not the shared shelves: the clips' source files,
// the music file, the overlay's file, the colour LUT the look
// grades through, the sticker's own photo, and — when this
// project's logo placement is switched on — the My Brand kit's
// logo file. The kit is a shared shelf, so its path is not the
// project's to store: the caller (the editor screen, which
// holds the loaded kit) hands it in, and it is only checked
// while the placement is on — a project that never shows the
// logo does not reference the file at all. The shelves
// themselves (every saved look, every sticker photo on the My
// Stickers shelf, the LUT shelf) are NOT walked: only the one
// file of each kind this project actually points at.

import 'dart:io';

import '../models/project.dart';

// One file a project points at: the friendly label the
// open-time notice names it by, and the path as stored.
class ProjectFileRef {
  // The name the user hears: "Clip 3" for the third clip on
  // the timeline, "Music", "Overlay video", "Overlay photo",
  // "Colour LUT", "Sticker photo", "Brand logo".
  final String label;

  // The file's path, exactly as the project (or, for the logo,
  // the brand kit) stores it.
  final String path;

  const ProjectFileRef({required this.label, required this.path});

  // Two references are the same reference when they name the
  // same part at the same path (keeps test comparisons and
  // list handling honest — plain values compare by value).
  @override
  bool operator ==(Object other) =>
      other is ProjectFileRef && other.label == label && other.path == path;

  @override
  int get hashCode => Object.hash(label, path);

  @override
  String toString() => 'ProjectFileRef($label, $path)';
}

// The real existence test the app runs: the file is on the
// phone (or it is not). Synchronous, like the editor's other
// existence checks (the logo's and overlay's export-time
// checks read the disk the same way), so the open-time check
// can run the moment the project and the brand kit have
// landed, with no extra waiting state to manage.
bool diskFileExists(String path) => File(path).existsSync();

// Every file [project] references, in the check's one stable
// order: the clips first, in timeline order (numbered from 1,
// the way the timeline shows them), then the music, the
// overlay, the colour LUT, the sticker photo, and the brand
// logo. [brandLogoPath] is the My Brand kit's logo file as the
// caller knows it; the logo is only listed while this
// project's logo placement is switched on AND the kit holds a
// file — the two halves of the logo feature (models/
// logo_settings.dart), read the same way the export reads
// them.
List<ProjectFileRef> projectFileRefs(
  Project project, {
  String? brandLogoPath,
}) {
  // The references, built in the stable order.
  final refs = <ProjectFileRef>[];

  // The clips, in timeline order, numbered from 1. Every clip
  // counts — an ignored clip is out of the export but still on
  // the timeline, and restoring it needs its file back.
  for (var i = 0; i < project.clips.length; i++) {
    refs.add(ProjectFileRef(
      label: 'Clip ${i + 1}',
      path: project.clips[i].sourcePath,
    ));
  }

  // The background music, when one is chosen.
  final musicPath = project.audio.musicPath;
  if (musicPath != null) {
    refs.add(ProjectFileRef(label: 'Music', path: musicPath));
  }

  // The picture-in-picture overlay's file, when one has been
  // picked (picked is what makes it the project's reference —
  // the placement's on/off switch only decides whether the
  // export draws it). A photo overlay is named as one.
  final overlay = project.overlay;
  if (overlay.sourcePath != null) {
    refs.add(ProjectFileRef(
      label: overlay.isImage ? 'Overlay photo' : 'Overlay video',
      path: overlay.sourcePath!,
    ));
  }

  // The colour LUT the look grades through, when one is loaded.
  final lutPath = project.filter.lutPath;
  if (lutPath != null) {
    refs.add(ProjectFileRef(label: 'Colour LUT', path: lutPath));
  }

  // The sticker's own photo, when the sticker is one of the
  // user's photos (an emoji or a badge is drawn, not read from
  // a file, so it is never a reference).
  if (project.sticker.imagePath.isNotEmpty) {
    refs.add(ProjectFileRef(
      label: 'Sticker photo',
      path: project.sticker.imagePath,
    ));
  }

  // The brand logo: this project's placement must be on AND
  // the kit must hold a file (see the header — the file is the
  // kit's, so the caller hands its path in).
  if (project.logo.isUsed &&
      brandLogoPath != null &&
      brandLogoPath.isNotEmpty) {
    refs.add(ProjectFileRef(label: 'Brand logo', path: brandLogoPath));
  }

  return refs;
}

// The references in [project] whose files are NOT there,
// checked through [fileExists] (the injectable seam: the app
// passes [diskFileExists]; tests pass a fake that answers from
// a set of surviving paths). The order is the reference order
// above, so the notice names the gaps the way the project is
// built — clips first, the rest after. An empty answer means
// everything the project points at is on the phone.
List<ProjectFileRef> missingProjectFiles(
  Project project, {
  String? brandLogoPath,
  required bool Function(String path) fileExists,
}) {
  return [
    for (final ref in projectFileRefs(project, brandLogoPath: brandLogoPath))
      if (!fileExists(ref.path)) ref,
  ];
}
