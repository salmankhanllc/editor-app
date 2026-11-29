// data_export.dart — "Download my data" (Settings → Account):
// writes everything this app holds about the user into ONE small
// JSON file the user can keep or share.
//
// The honest scope, which the file itself states: this app keeps
// very little. There is no server and no profile in the cloud —
// the export is the signed-in account's name and email (NEVER the
// password, its salt or its hash: those are not read here at all,
// the exporter only ever sees the account's public face), the
// user's standing choices, and a SUMMARY of the saved projects:
// how many there are, and each one's name and dates, read from
// the project library — the projects' full contents stay in the
// app, where the editor can open them. Exports the user already
// made live in their Gallery and are not the app's to hand out
// again.

import 'dart:convert';
import 'dart:io';

import '../settings/editor_defaults.dart';
import '../storage/project_library.dart';
import 'account_store.dart';

// Builds and writes the data-export file from the three stores.
class DataExporter {
  // Where the account's public face comes from.
  final AccountStore accountStore;

  // Where the standing choices come from.
  final DefaultsStore defaultsStore;

  // Where the saved-projects summary comes from: the project
  // library. Nullable: a caller without a library exports
  // "no project information" rather than failing the download.
  final ProjectLibrary? projectLibrary;

  // The folder the export file is written into (created if
  // needed). The Settings screen passes a folder inside the app's
  // temp area; the share step copies the file somewhere shareable
  // itself (see storage/media_saver.dart).
  final Directory directory;

  DataExporter({
    required this.accountStore,
    required this.defaultsStore,
    this.projectLibrary,
    required this.directory,
  });

  // The file name every export is written under. One fixed name:
  // a fresh download replaces the previous one, so stale copies
  // never pile up.
  static const String fileName = 'editor-my-data.json';

  // Builds the export's contents as a JSON string. Separated from
  // the file write so tests can read exactly what would be saved.
  Future<String> buildJson() async {
    // The signed-in account's PUBLIC face (null when signed out):
    // name + email only — the store's salt/hash never leave it.
    final account = await accountStore.currentUser();
    // The standing choices, with fallbacks for anything unsaved.
    final defaults = await defaultsStore.load();
    // The saved projects, as a summary from the library: the
    // count, and each project's name and dates (newest first,
    // the library's own order). No library handed in exports as
    // null; an empty library exports as a count of zero — both
    // truthful, neither a crash.
    Object? projects;
    final library = projectLibrary;
    if (library != null) {
      // The library's summaries (this read also runs the
      // one-time migration of any pre-library save, so an
      // upgraded phone's project is counted, not missed).
      final summaries = await library.list();
      projects = {
        'count': summaries.length,
        'projects': [
          for (final summary in summaries)
            {
              'name': summary.name,
              'created': summary.createdAt.toIso8601String(),
              'lastChanged': summary.updatedAt.toIso8601String(),
            },
        ],
      };
    }
    // The document itself, with a plain-words note about what it
    // is and — just as important — what it does not contain.
    final document = <String, Object?>{
      'app': 'Editor',
      'exportedAt': DateTime.now().toIso8601String(),
      'about':
          'Everything the Editor app keeps about you on this phone. '
              'Your password is not in this file — the app never '
              'stores it, only a scrambled check of it.',
      'account': account == null
          ? null
          : {'name': account.name, 'email': account.email},
      'settings': {
        'videoSize': defaults.canvas.name,
        'quality': defaults.quality.name,
        'autoSaveProject': defaults.autoSave,
        'accentColour': defaults.accentArgb,
      },
      'savedProjects': projects,
    };
    // Pretty-printed: the user may open this file and read it.
    return const JsonEncoder.withIndent('  ').convert(document);
  }

  // Writes the export into [directory] under [fileName] and
  // returns the written file, ready to be shared.
  Future<File> writeFile() async {
    // Make sure the folder exists before writing into it.
    // (Synchronous IO on purpose: this file is a few kilobytes,
    // written once per tap, and sync calls complete deterministically
    // everywhere — including automated tests, where real async file
    // writes can stall.)
    directory.createSync(recursive: true);
    // The target file inside it.
    final file = File('${directory.path}/$fileName');
    // Write the built JSON (a fresh write replaces the old export).
    file.writeAsStringSync(await buildJson());
    return file;
  }
}
