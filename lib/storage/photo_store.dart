// photo_store.dart — the remembered photo edit: the ONE photo the
// user was last editing, written to the phone on every change and
// read back when they tap Edit Photo again, so they resume exactly
// where they left off.
//
// It is deliberately separate from the video ProjectStore and the
// ProjectLibrary: a photo is not a video project, and it must
// never appear in the projects list. The whole edit travels as ONE
// JSON string under its own key of the shared key-value store (see
// account/key_value_store.dart), in the shape PhotoEdit.toJson
// produces.
//
// Loading is defensive, like every store here: anything unreadable
// (no save yet, damaged JSON, a field of the wrong shape) reads as
// "no remembered photo", NEVER as a crash — and so does a save
// whose photo file has been deleted from the phone since.

import 'dart:convert';
import 'dart:io';

import '../account/key_value_store.dart';
import '../models/photo_edit.dart';

// Saves and loads the remembered photo edit over a KeyValueStore.
class PhotoStore {
  // The key-value store the save lives in.
  final KeyValueStore _kv;

  PhotoStore(this._kv);

  // The one key the remembered photo edit is saved under.
  static const String _photoKey = 'photo.current';

  // Writes [edit] as the remembered photo edit, replacing the old.
  Future<void> save(PhotoEdit edit) async {
    await _kv.setString(_photoKey, jsonEncode(edit.toJson()));
  }

  // Reads the remembered photo edit back, or null when there is
  // nothing usable to resume: no save, unreadable JSON, or a photo
  // file that no longer exists on the phone. Never throws.
  Future<PhotoEdit?> load() async {
    try {
      // The raw saved string (null = never saved).
      final raw = await _kv.getString(_photoKey);
      if (raw == null) return null;
      // Decode and rebuild the edit value.
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final edit = PhotoEdit.fromJson(decoded.cast<String, dynamic>());
      // A deleted photo can never be edited or saved again —
      // keeping it would only offer the user a broken resume.
      if (!File(edit.sourcePath).existsSync()) return null;
      return edit;
    } catch (_) {
      // Any failure at all means "no remembered photo".
      return null;
    }
  }

  // Removes the save (the next load then reads as no photo).
  Future<void> clear() async {
    await _kv.remove(_photoKey);
  }
}
