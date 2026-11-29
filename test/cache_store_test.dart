// cache_store_test.dart — unit tests for the Settings Storage
// section's cache measuring/clearing and its byte formatting,
// against real temp folders on disk.

import 'dart:io';

import 'package:editor/storage/cache_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatBytes', () {
    test('bytes stay bytes under a kilobyte', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1), '1 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1023), '1023 B');
    });

    test('kilobytes get one decimal, dropped when whole', () {
      expect(formatBytes(1024), '1 KB');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(1536), '1.5 KB');
    });

    test('megabytes get one decimal, dropped when whole', () {
      expect(formatBytes(1024 * 1024), '1 MB');
      expect(formatBytes(3 * 1024 * 1024), '3 MB');
      expect(formatBytes(1024 * 1024 + 512 * 1024), '1.5 MB');
    });
  });

  group('CacheStore over a real temp folder', () {
    // The temp folder each test fills and measures.
    late Directory dir;
    // The store pointed at that folder.
    late CacheStore store;

    setUp(() async {
      // A fresh temp folder per test.
      dir = await Directory.systemTemp.createTemp('cache_store_test_');
      store = CacheStore(cacheDirOverride: dir);
    });

    tearDown(() async {
      // Remove the temp folder and everything the test put in it.
      await dir.delete(recursive: true);
    });

    test('sizeBytes sums every file, subfolders included', () async {
      // Two files at the top, one inside a subfolder.
      await File('${dir.path}/a.jpg').writeAsBytes(List.filled(100, 1));
      await File('${dir.path}/b.jpg').writeAsBytes(List.filled(250, 1));
      final sub = await Directory('${dir.path}/sub').create();
      await File('${sub.path}/c.jpg').writeAsBytes(List.filled(50, 1));

      // 100 + 250 + 50, wherever the files sit.
      expect(await store.sizeBytes(), 400);
    });

    test('a missing folder measures zero and clears as a no-op',
        () async {
      // A store pointed at a folder that does not exist.
      final missing =
          CacheStore(cacheDirOverride: Directory('${dir.path}/nope'));
      expect(await missing.sizeBytes(), 0);
      // Clearing it must simply do nothing (and not throw).
      await missing.clear();
      expect(await Directory('${dir.path}/nope').exists(), isFalse);
    });

    test('clear empties the folder but keeps the folder itself',
        () async {
      // Fill the cache: a file and a subfolder with a file.
      await File('${dir.path}/a.jpg').writeAsBytes(List.filled(100, 1));
      final sub = await Directory('${dir.path}/sub').create();
      await File('${sub.path}/c.jpg').writeAsBytes(List.filled(50, 1));
      expect(await store.sizeBytes(), 150);

      // Clear, then: folder still there, nothing inside it.
      await store.clear();
      expect(await dir.exists(), isTrue);
      expect(await dir.list().isEmpty, isTrue);
      expect(await store.sizeBytes(), 0);
    });
  });
}
