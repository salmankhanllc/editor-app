// project_package.dart — a whole project as ONE portable file:
// the project's payload plus copies of every media file it uses,
// packed into a single ZIP the user can keep, send, and bring
// back — on this phone or another one.
//
// Why this exists (KAPWING-TEARDOWN.md KW11, ANIMATE-TEARDOWN.md
// A11): the project is the user's plain document, never a tenant
// of this app. A package puts that document — and the footage it
// points at — into one file the user holds, so their work can
// travel and outlive any single install. The package lives on the
// FRONT shelf (the Library tab's menu and header), never in a
// debug menu, and its size is computed and shown BEFORE anything
// is built (see PackagePlan).
//
// The ZIP itself: the `archive` package is not a dependency of
// this app, so the container is written and read HERE, in pure
// Dart — stored entries only (method 0, no compression: video and
// song files are already compressed, so storing them loses
// nothing and keeps the code small and exactly specified). The
// writer streams file entries (two passes: one to checksum, one
// to copy), so a package holding hundreds of megabytes never
// loads them into memory. ZIP64 is not supported: a single file
// or archive past 4 GB is refused plainly instead of corrupting.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../storage/project_library.dart';

// ---- CRC-32 ------------------------------------------------------

// The CRC-32 lookup table (IEEE 802.3 polynomial, reflected —
// the checksum every ZIP entry carries), built once.
final List<int> _crcTable = _buildCrcTable();

// Builds the 256-entry CRC-32 table.
List<int> _buildCrcTable() {
  // One slot per possible byte value.
  final table = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    // This byte's checksum contribution, bit by bit.
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}

// A running CRC-32: feed it chunks, read the finished value.
class Crc32 {
  // The running state (starts inverted, per the ZIP spec).
  int _state = 0xFFFFFFFF;

  // Feeds one chunk of bytes into the checksum.
  void add(List<int> bytes) {
    // Walk the chunk, folding each byte through the table.
    var c = _state;
    for (final byte in bytes) {
      c = _crcTable[(c ^ byte) & 0xFF] ^ (c >> 8);
    }
    _state = c;
  }

  // The finished checksum (the final inversion applied).
  int get value => _state ^ 0xFFFFFFFF;
}

// The CRC-32 of an in-memory byte list, in one call.
int crc32Of(List<int> bytes) {
  // A fresh running checksum over the whole list.
  final crc = Crc32()..add(bytes);
  return crc.value;
}

// The CRC-32 and length of a file on disk, streamed in chunks —
// the package writer's first pass over a media file, so the local
// header can carry the numbers before the bytes themselves are
// copied (stored entries have no data descriptor here).
Future<({int crc, int length})> crc32OfFile(File file) async {
  // The running checksum and the running byte count.
  final crc = Crc32();
  var length = 0;
  // Stream the file through both.
  await for (final chunk in file.openRead()) {
    crc.add(chunk);
    length += chunk.length;
  }
  return (crc: crc.value, length: length);
}

// ---- the stored-ZIP container -------------------------------------

// A ZIP file (or an entry in one) is not what this code can read
// or write: not a ZIP at all, a compressed entry, a corrupt
// checksum, a shape past the plain format's limits. The message
// is the engine's own wording; the package service turns it into
// the user's plain words at the boundary where it knows WHICH
// failure it is looking at.
class ZipFormatException implements Exception {
  // What is wrong, in the engine's words.
  final String message;

  const ZipFormatException(this.message);

  @override
  String toString() => message;
}

// One entry to write into a ZIP: a name, and where its bytes live.
abstract class ZipEntrySource {
  // The entry's name inside the archive (forward slashes).
  String get name;

  // When the entry was last changed (rides in the header).
  DateTime get modified;
}

// An entry whose bytes are already in memory (the two JSON files
// of a project package — always small).
class ZipBytesEntry implements ZipEntrySource {
  @override
  final String name;

  // The entry's whole content.
  final List<int> bytes;

  @override
  final DateTime modified;

  ZipBytesEntry(this.name, this.bytes, {DateTime? modified})
      : modified = modified ?? DateTime.now();
}

// An entry whose bytes are a file on disk (a media file — copied
// by streaming, never loaded whole).
class ZipFileEntry implements ZipEntrySource {
  @override
  final String name;

  // The file whose bytes the entry will hold.
  final File file;

  @override
  final DateTime modified;

  ZipFileEntry(this.name, this.file, {DateTime? modified})
      : modified = modified ?? DateTime.now();
}

// DOS date/time, the ZIP header's clock: years 1980–2107, two-
// second steps. Out-of-range years clamp to the nearest edge.
({int date, int time}) _dosDateTime(DateTime when) {
  // The year, pinned into the representable range.
  final year = when.year.clamp(1980, 2107);
  return (
    date: ((year - 1980) << 9) | (when.month << 5) | when.day,
    time: (when.hour << 11) | (when.minute << 5) | (when.second >> 1),
  );
}

// Writes [entries] to [out] as a stored-entries ZIP: local file
// headers, the entries' bytes, the central directory, and the
// end-of-central-directory record — the plain ZIP shape every
// archive tool on every platform can open.
Future<void> writeStoredZip(File out, List<ZipEntrySource> entries) async {
  // The writer's sink; offsets are tracked by hand because the
  // central directory must point back at each local header.
  final sink = out.openWrite();
  // The central-directory records, one per entry, in write order.
  final central = <Uint8List>[];
  // Where the write head stands (the running archive offset).
  var offset = 0;
  try {
    // Appends bytes to the archive and advances the head.
    Future<void> emit(List<int> bytes) async {
      sink.add(bytes);
      offset += bytes.length;
    }

    for (final entry in entries) {
      // The entry name's UTF-8 bytes (the header counts bytes).
      final nameBytes = utf8.encode(entry.name);
      // The entry's checksum and length — computed BEFORE the
      // header is written, because a stored entry's header
      // carries them (no data descriptor follows the data here).
      final int crc;
      final int length;
      // The entry's bytes source, for the data pass below.
      final List<int>? memoryBytes;
      final File? diskFile;
      if (entry is ZipBytesEntry) {
        // In-memory bytes: checksum them directly.
        crc = crc32Of(entry.bytes);
        length = entry.bytes.length;
        memoryBytes = entry.bytes;
        diskFile = null;
      } else if (entry is ZipFileEntry) {
        // A file: the first streaming pass finds both numbers.
        final found = await crc32OfFile(entry.file);
        crc = found.crc;
        length = found.length;
        memoryBytes = null;
        diskFile = entry.file;
      } else {
        // No other source kind exists; refuse rather than guess.
        throw ZipFormatException('Unknown ZIP entry source: $entry');
      }
      // The plain format's ceiling: past 4 GB a size or offset
      // no longer fits its field (ZIP64 lives elsewhere).
      if (length > 0xFFFFFFFF || offset > 0xFFFFFFFF) {
        throw const ZipFormatException(
          'A file in this package is too large for the package format.',
        );
      }
      // This entry's local-header offset, remembered for the
      // central directory.
      final localOffset = offset;
      // The entry's DOS date/time.
      final dos = _dosDateTime(entry.modified);
      // The local file header (30 bytes + the name).
      final local = ByteData(30);
      local.setUint32(0, 0x04034b50, Endian.little); // signature
      local.setUint16(4, 20, Endian.little); // version needed
      local.setUint16(6, 0x0800, Endian.little); // flag: UTF-8 names
      local.setUint16(8, 0, Endian.little); // method 0 = stored
      local.setUint16(10, dos.time, Endian.little);
      local.setUint16(12, dos.date, Endian.little);
      local.setUint32(14, crc, Endian.little);
      local.setUint32(18, length, Endian.little); // compressed size
      local.setUint32(22, length, Endian.little); // plain size
      local.setUint16(26, nameBytes.length, Endian.little);
      local.setUint16(28, 0, Endian.little); // no extra field
      await emit(local.buffer.asUint8List());
      await emit(nameBytes);
      // The data pass: the bytes themselves.
      if (memoryBytes != null) {
        await emit(memoryBytes);
      } else {
        // Stream the file through in chunks (second pass).
        await for (final chunk in diskFile!.openRead()) {
          sink.add(chunk);
          offset += chunk.length;
        }
      }
      // The central-directory record for this entry (46 bytes +
      // the name), kept until the directory is written at the end.
      final record = ByteData(46);
      record.setUint32(0, 0x02014b50, Endian.little); // signature
      record.setUint16(4, 20, Endian.little); // version made by
      record.setUint16(6, 20, Endian.little); // version needed
      record.setUint16(8, 0x0800, Endian.little); // flag: UTF-8 names
      record.setUint16(10, 0, Endian.little); // method 0 = stored
      record.setUint16(12, dos.time, Endian.little);
      record.setUint16(14, dos.date, Endian.little);
      record.setUint32(16, crc, Endian.little);
      record.setUint32(20, length, Endian.little);
      record.setUint32(24, length, Endian.little);
      record.setUint16(28, nameBytes.length, Endian.little);
      // Bytes 30–42 (extra/comment/disk/attributes) stay zero.
      record.setUint32(42, localOffset, Endian.little);
      // The record plus its name bytes, as one emit-ready list.
      final recordBytes = BytesBuilder()
        ..add(record.buffer.asUint8List())
        ..add(nameBytes);
      central.add(recordBytes.toBytes());
    }
    // The central directory starts here.
    final centralOffset = offset;
    // Every record, in entry order.
    var centralSize = 0;
    for (final record in central) {
      sink.add(record);
      centralSize += record.length;
    }
    // The end-of-central-directory record (22 bytes).
    final end = ByteData(22);
    end.setUint32(0, 0x06054b50, Endian.little); // signature
    // Bytes 4–8 (this disk / the directory's disk) stay zero.
    end.setUint16(8, central.length, Endian.little); // entries here
    end.setUint16(10, central.length, Endian.little); // entries total
    end.setUint32(12, centralSize, Endian.little);
    end.setUint32(16, centralOffset, Endian.little);
    // Byte 20 (comment length) stays zero: no comment.
    sink.add(end.buffer.asUint8List());
    // The archive is complete once the sink has flushed.
    await sink.flush();
  } finally {
    // Always close — a failed write leaves a partial file the
    // caller deletes, never an open handle.
    await sink.close();
  }
}

// One entry of a read ZIP, from its central-directory record.
class ZipEntryInfo {
  // The entry's name inside the archive.
  final String name;

  // The entry's plain (uncompressed) length in bytes.
  final int length;

  // The checksum the entry's bytes must match.
  final int crc;

  // Where the entry's local header sits in the file.
  final int localHeaderOffset;

  const ZipEntryInfo({
    required this.name,
    required this.length,
    required this.crc,
    required this.localHeaderOffset,
  });
}

// A stored-entries ZIP opened for reading: its entry list from
// the central directory, whole-entry reads for small files, and
// streamed extraction for large ones. Compressed entries (any
// method but 0) are refused — this app only ever writes stored
// packages, and a foreign compressed file is not one of ours.
class StoredZipReader {
  // The file being read.
  final File _file;

  // The entries, by name.
  final Map<String, ZipEntryInfo> _entries;

  StoredZipReader._(this._file, this._entries);

  // Every entry name in the archive, in directory order.
  List<String> get entryNames => _entries.keys.toList();

  // True when the archive holds an entry with this name.
  bool hasEntry(String name) => _entries.containsKey(name);

  // Opens [file] as a ZIP: finds the end-of-central-directory
  // record (scanning the tail — an archive comment of up to
  // 64 KB may follow the directory) and reads the directory.
  // Throws ZipFormatException when the shape is not a plain ZIP.
  static Future<StoredZipReader> open(File file) async {
    // The file must at least hold an end record.
    final total = await file.length();
    if (total < 22) {
      throw const ZipFormatException('Not a ZIP file.');
    }
    // The tail window: the end record plus the longest comment.
    final tailLength = total < 65557 ? total : 65557;
    // The tail's bytes, read in one go.
    final raf = await file.open();
    try {
      // Position at the tail's start and read it in.
      await raf.setPosition(total - tailLength);
      final tail = await raf.read(tailLength);
      // Scan BACKWARD for the end record's signature — the last
      // one wins (a comment could hold the same four bytes).
      var endAt = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (tail[i] == 0x50 &&
            tail[i + 1] == 0x4B &&
            tail[i + 2] == 0x05 &&
            tail[i + 3] == 0x06) {
          endAt = i;
          break;
        }
      }
      if (endAt < 0) {
        throw const ZipFormatException('Not a ZIP file.');
      }
      // The end record's fields.
      final end = ByteData.sublistView(tail, endAt, endAt + 22);
      // A multi-disk archive is not a shape this reader follows.
      if (end.getUint16(4, Endian.little) != 0 ||
          end.getUint16(6, Endian.little) != 0) {
        throw const ZipFormatException('Not a plain ZIP file.');
      }
      // The directory's place and size.
      final count = end.getUint16(10, Endian.little);
      final centralSize = end.getUint32(12, Endian.little);
      final centralOffset = end.getUint32(16, Endian.little);
      // Read the whole central directory in one go (it is small:
      // a few dozen bytes per entry).
      await raf.setPosition(centralOffset);
      final central = await raf.read(centralSize);
      // Walk the records, building the entry map.
      final entries = <String, ZipEntryInfo>{};
      var at = 0;
      for (var n = 0; n < count; n++) {
        // A record needs its 46 fixed bytes inside the window.
        if (at + 46 > central.length) {
          throw const ZipFormatException('A damaged ZIP directory.');
        }
        // The record's fixed fields.
        final record = ByteData.sublistView(central, at, at + 46);
        if (record.getUint32(0, Endian.little) != 0x02014b50) {
          throw const ZipFormatException('A damaged ZIP directory.');
        }
        // Only stored entries can be read here.
        if (record.getUint16(10, Endian.little) != 0) {
          throw const ZipFormatException(
            'This ZIP holds compressed files, which this app cannot open.',
          );
        }
        // The name's length and the variable fields' lengths.
        final nameLength = record.getUint16(28, Endian.little);
        final extraLength = record.getUint16(30, Endian.little);
        final commentLength = record.getUint16(32, Endian.little);
        // The name itself (UTF-8, as this app writes it).
        final name = utf8.decode(
          central.sublist(at + 46, at + 46 + nameLength),
        );
        entries[name] = ZipEntryInfo(
          name: name,
          length: record.getUint32(24, Endian.little),
          crc: record.getUint32(16, Endian.little),
          localHeaderOffset: record.getUint32(42, Endian.little),
        );
        // Step over this record and its variable fields.
        at += 46 + nameLength + extraLength + commentLength;
      }
      return StoredZipReader._(file, entries);
    } finally {
      // The directory is read; the handle's work is done (entry
      // reads open their own).
      await raf.close();
    }
  }

  // Where one entry's data begins: its local header's end. The
  // LOCAL header's name/extra lengths rule here (they may differ
  // from the central record's), so the header is read for real.
  Future<int> _dataStart(ZipEntryInfo entry) async {
    // Read the local header's fixed 30 bytes.
    final raf = await _file.open();
    try {
      await raf.setPosition(entry.localHeaderOffset);
      final header = await raf.read(30);
      // The header must be a local file header.
      if (header.length < 30 ||
          ByteData.sublistView(header).getUint32(0, Endian.little) !=
              0x04034b50) {
        throw const ZipFormatException('A damaged ZIP file.');
      }
      // The local name/extra lengths.
      final view = ByteData.sublistView(header);
      final nameLength = view.getUint16(26, Endian.little);
      final extraLength = view.getUint16(28, Endian.little);
      return entry.localHeaderOffset + 30 + nameLength + extraLength;
    } finally {
      await raf.close();
    }
  }

  // One entry's whole content (for the small JSON files). The
  // checksum is verified — damaged bytes never pass as content.
  Future<List<int>> readEntry(String name) async {
    // The entry must exist.
    final entry = _entries[name];
    if (entry == null) {
      throw ZipFormatException('No such entry in the ZIP: $name');
    }
    // Read exactly the entry's bytes from its data start.
    final start = await _dataStart(entry);
    final raf = await _file.open();
    try {
      await raf.setPosition(start);
      final bytes = await raf.read(entry.length);
      // A short read is a damaged file, not a short entry.
      if (bytes.length != entry.length) {
        throw const ZipFormatException('A damaged ZIP file.');
      }
      // The checksum must match the directory's word.
      if (crc32Of(bytes) != entry.crc) {
        throw const ZipFormatException(
          'A file in this ZIP is damaged (its checksum does not match).',
        );
      }
      return bytes;
    } finally {
      await raf.close();
    }
  }

  // Streams one entry out to [dest] (for media files — never
  // held whole in memory), verifying the checksum as it goes. A
  // failed extraction deletes the partial copy: a half file must
  // never be mistaken for the real media.
  Future<void> extractEntry(String name, File dest) async {
    // The entry must exist.
    final entry = _entries[name];
    if (entry == null) {
      throw ZipFormatException('No such entry in the ZIP: $name');
    }
    // The entry's data start.
    final start = await _dataStart(entry);
    // The destination's folder must exist first.
    await dest.parent.create(recursive: true);
    // The running checksum over the copied bytes.
    final crc = Crc32();
    // Stream the entry's byte range through to the destination.
    final sink = dest.openWrite();
    try {
      // Bytes still to copy.
      var remaining = entry.length;
      // Read the range in chunks from the data start.
      final stream = _file.openRead(start, start + entry.length);
      await for (final chunk in stream) {
        crc.add(chunk);
        sink.add(chunk);
        remaining -= chunk.length;
      }
      // The copy must be complete before it is believed.
      await sink.flush();
      if (remaining != 0 || crc.value != entry.crc) {
        throw const ZipFormatException(
          'A file in this ZIP is damaged (its checksum does not match).',
        );
      }
    } catch (_) {
      // No partial copy survives a failed extraction.
      await sink.close();
      if (await dest.exists()) await dest.delete();
      rethrow;
    }
    await sink.close();
  }
}

// ---- media references in a project payload -------------------------

// One media file a project payload points at: a clip's source, the
// music file, or the colour LUT. The payload's own JSON shape is
// the map Project.toJson produces — packages rewrite THE MAP, so
// no field of a save can be lost by a decode/re-encode round in
// between (the round-trip law: an imported payload equals the
// original except for id, name suffix and media paths).
class PackageMediaRef {
  // The file's path as the payload states it (on export: the
  // phone path; in a package's project.json: the entry name).
  final String path;

  // The display name the payload keeps for it (a clip's fileName,
  // the music name, the LUT name) — the name a missing file is
  // reported by. Falls back to the path's own last part.
  final String displayName;

  // The package entry this reference travels as:
  // "media/<order>_<safe file name>". Assigned in scan order by
  // the EXPORT side; the export rewrites the payload's paths to
  // these names, so an import finds each reference's path
  // already stating its entry name and reads it from there.
  final String entryName;

  const PackageMediaRef({
    required this.path,
    required this.displayName,
    required this.entryName,
  });
}

// A file name made safe for a ZIP entry and a file system: only
// letters, digits, dot, dash and underscore survive; everything
// else becomes an underscore (the LUT store's sanitising habit).
String _safeFileName(String name) {
  // Replace every unsafe character.
  final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  // A name that sanitised away to nothing still needs a name.
  return safe.isEmpty ? 'file' : safe;
}

// The last part of a path (either separator — a package entry
// name always uses forward slashes, a phone path may not).
String _baseName(String path) {
  // Split on both separators and take the tail.
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? path : parts.last;
}

// Every media reference in a payload, in the package's fixed
// order — clips in timeline order, then the music, then the LUT —
// deduplicated by path (two clips cut from one file travel as
// ONE copy, and both references rewrite to it).
List<PackageMediaRef> scanMediaRefs(Map<String, dynamic> payload) {
  // The references, in order, and the paths already taken.
  final refs = <PackageMediaRef>[];
  final seen = <String>{};
  // Adds one reference (a null/empty/duplicated path adds none).
  void add(Object? rawPath, Object? rawName) {
    // Only a real, non-empty path string is a reference.
    if (rawPath is! String || rawPath.isEmpty) return;
    // A path already listed travels once.
    if (!seen.add(rawPath)) return;
    // The display name: the payload's own, or the path's tail.
    final display = rawName is String && rawName.isNotEmpty
        ? rawName
        : _baseName(rawPath);
    refs.add(PackageMediaRef(
      path: rawPath,
      displayName: display,
      entryName: 'media/${refs.length}_${_safeFileName(_baseName(rawPath))}',
    ));
  }

  // The clips, in timeline order.
  final clips = payload['clips'];
  if (clips is List) {
    for (final raw in clips) {
      if (raw is Map) add(raw['sourcePath'], raw['fileName']);
    }
  }
  // The music file.
  final audio = payload['audio'];
  if (audio is Map) add(audio['musicPath'], audio['musicName']);
  // The colour LUT.
  final filter = payload['filter'];
  if (filter is Map) add(filter['lutPath'], filter['lutName']);
  return refs;
}

// Rewrites a payload's media paths through [byPath] (old path →
// new path), in place, on the three fields scanMediaRefs reads.
// A path the map does not know is left exactly as it was.
void rewriteMediaPaths(
  Map<String, dynamic> payload,
  Map<String, String> byPath,
) {
  // One field, rewritten when the map knows its path.
  String? rewrite(Object? raw) {
    if (raw is String && byPath.containsKey(raw)) return byPath[raw];
    return raw as String?;
  }

  // The clips' source paths.
  final clips = payload['clips'];
  if (clips is List) {
    for (final raw in clips) {
      if (raw is Map && raw['sourcePath'] is String) {
        raw['sourcePath'] = rewrite(raw['sourcePath']);
      }
    }
  }
  // The music path.
  final audio = payload['audio'];
  if (audio is Map && audio['musicPath'] is String) {
    audio['musicPath'] = rewrite(audio['musicPath']);
  }
  // The LUT path.
  final filter = payload['filter'];
  if (filter is Map && filter['lutPath'] is String) {
    filter['lutPath'] = rewrite(filter['lutPath']);
  }
}

// A deep copy of a JSON-shaped map (through its own encoding, so
// the copy shares nothing with the original).
Map<String, dynamic> _deepCopyJson(Map<String, dynamic> map) {
  // Encode then decode: JSON values only, fully detached.
  return (jsonDecode(jsonEncode(map)) as Map).cast<String, dynamic>();
}

// ---- the package plan (export, measured BEFORE anything is built) --

// One reference measured against the phone: does its file exist,
// and how big is it? The plan is what the share dialog shows.
class PlannedMediaRef {
  // The reference itself.
  final PackageMediaRef ref;

  // True when the file is on the phone to be copied.
  final bool exists;

  // The file's size in bytes (0 when it is missing).
  final int sizeBytes;

  const PlannedMediaRef({
    required this.ref,
    required this.exists,
    required this.sizeBytes,
  });
}

// The whole export, measured before anything is built: every
// reference checked against the disk, the total size summed —
// the dialog's numbers, and the builder's instructions.
class PackagePlan {
  // Every reference, measured, in scan order.
  final List<PlannedMediaRef> refs;

  const PackagePlan(this.refs);

  // How many files will actually be copied into the package.
  int get presentCount => refs.where((r) => r.exists).length;

  // The references whose files are NOT on the phone — named in
  // the dialog before anything is built, never silently skipped.
  List<PlannedMediaRef> get missing =>
      refs.where((r) => !r.exists).toList();

  // The total size of the files that will be copied, in bytes.
  int get totalBytes =>
      refs.fold(0, (sum, r) => sum + (r.exists ? r.sizeBytes : 0));
}

// What an import produced: the created project's summary and how
// many of the package's media files were not in it.
class ImportedPackage {
  // The new project's catalogue card.
  final ProjectSummary summary;

  // How many referenced media files the package did not hold.
  final int missingCount;

  const ImportedPackage({required this.summary, required this.missingCount});
}

// A package operation failed in a way the user must hear about,
// in plain words — the message is shown exactly as written here.
class ProjectPackageException implements Exception {
  // The plain-words reason.
  final String message;

  const ProjectPackageException(this.message);

  @override
  String toString() => message;
}

// What every project-package service must be able to do: measure
// an export, build one, and import one back into the library.
abstract class ProjectPackageService {
  // Measures the export of the project whose payload is
  // [payloadJson]: every media reference checked against the
  // disk, sizes summed. Builds nothing.
  Future<PackagePlan> planExport(Map<String, dynamic> payloadJson);

  // Builds the package for [projectName] from [payloadJson]
  // following [plan] (measured from the same payload): the ZIP
  // lands in the app's cache folder, ready to be shared. Missing
  // files are simply absent — their references still rewrite to
  // their entry names, so an import names the gap instead of
  // pointing at the exporter's phone paths.
  Future<File> buildExport({
    required String projectName,
    required Map<String, dynamic> payloadJson,
    required PackagePlan plan,
  });

  // Imports the package at [packagePath] into [library]: the
  // manifest is checked (anything else is refused with "This
  // file is not an Editor project package."), the media is
  // unpacked into the app's own files under imported/<new id>/,
  // the payload's paths are rewritten to the unpacked copies,
  // and the project is created with a fresh id. Media entries
  // the package does not hold import as references to files
  // that do not exist — counted in the result, so the caller
  // can say so — and the library's own lenient load keeps those
  // clips out of the opened timeline, as it does for any video
  // deleted from the phone.
  Future<ImportedPackage> importPackage({
    required String packagePath,
    required ProjectLibrary library,
  });
}

// The production package service. The two folders it needs — the
// cache folder (where a built package waits to be shared) and
// the files folder (where imported media lives for good) — come
// from the platform side through the "editor/storage" channel,
// the LutStore/AppInstaller pattern; tests inject their own
// folder answers instead.
class AppProjectPackageService implements ProjectPackageService {
  // The platform channel that answers the app's folders. The
  // name must match MainActivity.kt exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  // The files-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _filesDirOverride;

  // The cache-folder answer, injected by tests (null = ask the
  // platform).
  final Future<String?> Function()? _cacheDirOverride;

  AppProjectPackageService({
    Future<String?> Function()? filesDirPath,
    Future<String?> Function()? cacheDirPath,
  })  : _filesDirOverride = filesDirPath,
        _cacheDirOverride = cacheDirPath;

  // Asks the platform for one folder ('filesDirPath' or
  // 'cacheDirPath' on the storage channel). A platform that
  // cannot answer (a non-Android build, a channel error) answers
  // null — the caller then refuses plainly: building a package
  // into a guessed folder (Dart's systemTemp is the app's code
  // cache on Android, which no share sheet can serve) would be
  // worse than not building it.
  Future<String?> _askDir(String method) async {
    try {
      return await _channel.invokeMethod<String>(method);
    } catch (_) {
      // No answer is an answer: the folder is unknown.
      return null;
    }
  }

  // The app's private files folder (imported media's home).
  Future<String?> _filesDir() async =>
      _filesDirOverride != null ? _filesDirOverride() : _askDir('filesDirPath');

  // The app's cache folder (a built package's waiting room).
  Future<String?> _cacheDir() async =>
      _cacheDirOverride != null ? _cacheDirOverride() : _askDir('cacheDirPath');

  @override
  Future<PackagePlan> planExport(Map<String, dynamic> payloadJson) async {
    // Measure every reference the payload names.
    final planned = <PlannedMediaRef>[];
    for (final ref in scanMediaRefs(payloadJson)) {
      // The file as it stands on this phone.
      final file = File(ref.path);
      // Its existence and (when real) its size.
      final exists = await file.exists();
      planned.add(PlannedMediaRef(
        ref: ref,
        exists: exists,
        sizeBytes: exists ? await file.length() : 0,
      ));
    }
    return PackagePlan(planned);
  }

  @override
  Future<File> buildExport({
    required String projectName,
    required Map<String, dynamic> payloadJson,
    required PackagePlan plan,
  }) async {
    // The cache folder the package is built in.
    final cache = await _cacheDir();
    if (cache == null) {
      throw const ProjectPackageException(
        'There is no room to build the package on this phone.',
      );
    }
    // The payload copy that travels: its media paths rewritten
    // to package entry names (present AND missing alike — an
    // import must never inherit this phone's paths).
    final travelling = _deepCopyJson(payloadJson);
    rewriteMediaPaths(travelling, {
      for (final planned in plan.refs) planned.ref.path: planned.ref.entryName,
    });
    // The manifest: what this file is, whose project, and when.
    final manifest = {
      'app': 'Editor',
      'kind': 'project-package',
      'version': 1,
      'projectName': projectName,
      'createdAt': DateTime.now().toIso8601String(),
    };
    // The entries, in a fixed order: manifest, project, media.
    final entries = <ZipEntrySource>[
      ZipBytesEntry('package.json', utf8.encode(jsonEncode(manifest))),
      ZipBytesEntry('project.json', utf8.encode(jsonEncode(travelling))),
      // One entry per file that is actually on the phone.
      for (final planned in plan.refs)
        if (planned.exists)
          ZipFileEntry(planned.ref.entryName, File(planned.ref.path)),
    ];
    // The package's own file name: the project's name, made
    // filename-safe, with a counter when the cache already holds
    // one of the same name (an earlier share not yet cleaned up).
    final base = _safeFileName(projectName.trim());
    var out = File('$cache/${base}_package.zip');
    var attempt = 2;
    while (await out.exists()) {
      out = File('$cache/${base}_package_$attempt.zip');
      attempt++;
    }
    try {
      // Write the archive.
      await writeStoredZip(out, entries);
    } on ZipFormatException catch (e) {
      // A half-built package is deleted, never shared.
      if (await out.exists()) await out.delete();
      throw ProjectPackageException(e.message);
    }
    return out;
  }

  @override
  Future<ImportedPackage> importPackage({
    required String packagePath,
    required ProjectLibrary library,
  }) async {
    // The file the user picked must be there to read.
    final file = File(packagePath);
    if (!await file.exists()) {
      throw const ProjectPackageException(
        'That file could not be found.',
      );
    }
    // The refusal every wrong file earns, worded once.
    const refusal = 'This file is not an Editor project package.';
    // Open the archive and read its manifest. Anything that is
    // not a readable package at all is refused with those words.
    final StoredZipReader reader;
    final Map<String, dynamic> manifest;
    try {
      reader = await StoredZipReader.open(file);
      // The manifest must exist and parse as a JSON object.
      final raw = await reader.readEntry('package.json');
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) throw const ZipFormatException('bad manifest');
      manifest = decoded.cast<String, dynamic>();
    } catch (_) {
      // Not a ZIP, no manifest, an unreadable manifest — one
      // plain answer for all of them.
      throw const ProjectPackageException(refusal);
    }
    // The manifest must say this is one of ours, of the version
    // this app reads.
    if (manifest['app'] != 'Editor' ||
        manifest['kind'] != 'project-package' ||
        manifest['version'] != 1) {
      throw const ProjectPackageException(refusal);
    }
    // The project payload: a package with a sound manifest but
    // an unreadable project is DAMAGED, a different plain word.
    final Map<String, dynamic> payload;
    try {
      // The payload must exist and parse as a JSON object.
      final raw = await reader.readEntry('project.json');
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) throw const ZipFormatException('bad project');
      payload = decoded.cast<String, dynamic>();
    } catch (_) {
      throw const ProjectPackageException(
        'This package is damaged — its project could not be read.',
      );
    }
    // The package's project name (a damaged one falls back to a
    // plain label rather than refusing the whole import).
    final rawName = manifest['projectName'];
    final projectName = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : 'Imported project';
    // The references the payload names, and which of them the
    // package actually holds. In a package's project.json the
    // paths ARE the entry names (the export rewrote them), so a
    // reference is held exactly when an entry carries its path.
    // A path that is not shaped like one of this app's entry
    // names ("media/<file>", no further folders, no "..") cannot
    // be an entry at all — it counts as missing, and it is never
    // used to build a file path on this phone.
    final refs = scanMediaRefs(payload);
    // One reference's entry name, when its path is shaped like
    // one; null when it is not (and therefore not held).
    String? entryNameOf(PackageMediaRef ref) {
      // The shape this app's exporter writes, exactly.
      final shaped = RegExp(r'^media/[A-Za-z0-9._-]+$');
      if (!shaped.hasMatch(ref.path) || ref.path.contains('..')) {
        return null;
      }
      return ref.path;
    }

    final missingCount = refs
        .where((ref) =>
            entryNameOf(ref) == null ||
            !reader.hasEntry(entryNameOf(ref)!))
        .length;
    // The imported project's name: the package's own, unless the
    // library already holds one with that name — then it says it
    // was imported (and counts up if even that is taken).
    final taken = (await library.list()).map((s) => s.name).toSet();
    var name = projectName;
    if (taken.contains(name)) {
      name = '$projectName (imported)';
      var attempt = 2;
      while (taken.contains(name)) {
        name = '$projectName (imported $attempt)';
        attempt++;
      }
    }
    // Imported media's home: the app's files folder.
    final filesDir = await _filesDir();
    if (filesDir == null) {
      throw const ProjectPackageException(
        'There is no room to unpack the package on this phone.',
      );
    }
    // Create the project: the library mints the fresh id, then
    // the payload builder unpacks the media under imported/<id>/
    // and rewrites the paths to the unpacked copies. A reference
    // the package does not hold rewrites to the path its copy
    // WOULD have had — a file that does not exist, so the gap
    // stays visible in the stored project instead of pointing
    // back at the sender's phone.
    final summary = await library.importProject(
      name: name,
      buildPayload: (newId) async {
        // This project's own unpacking folder.
        final dir = Directory('$filesDir/imported/$newId');
        try {
          // The payload copy that will be stored.
          final stored = _deepCopyJson(payload);
          // Each reference's new home, present or absent alike.
          final targets = <String, String>{};
          for (final ref in refs) {
            // The reference's entry name (null when its path is
            // not shaped like one — nothing was held for it).
            final entryName = entryNameOf(ref);
            // Where this reference's copy lives (or would live):
            // under the project's folder, at the entry's own
            // relative path — or, for an unshaped path, at a
            // plain file name derived from it, so the stored
            // project still points inside its own folder and
            // nowhere else on the phone.
            final relative = entryName ??
                'media/${refs.indexOf(ref)}_'
                    '${_safeFileName(_baseName(ref.path))}';
            final target = '${dir.path}/$relative';
            targets[ref.path] = target;
            // A held entry is unpacked for real.
            if (entryName != null && reader.hasEntry(entryName)) {
              await reader.extractEntry(entryName, File(target));
            }
          }
          // Point the stored payload at the unpacked copies.
          rewriteMediaPaths(stored, targets);
          return stored;
        } on ZipFormatException catch (e) {
          // A damaged entry mid-unpack: clear the half-unpacked
          // folder (the library writes nothing when the builder
          // throws, so no project is left behind either).
          if (await dir.exists()) await dir.delete(recursive: true);
          throw ProjectPackageException(
            'This package is damaged — ${e.message}',
          );
        }
      },
    );
    return ImportedPackage(summary: summary, missingCount: missingCount);
  }
}
