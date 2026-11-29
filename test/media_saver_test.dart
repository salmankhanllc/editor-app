// media_saver_test.dart — unit tests for the Dart side of the
// "editor/media" platform channel (lib/storage/media_saver.dart).
//
// The Android side is replaced by a mock channel handler, so these
// tests prove the Dart contract the Kotlin side must honour: the right
// method names, the right arguments, the returned location passed
// through untouched, and — LESSONS.md rule 3 — platform failures
// surfacing with their REAL message, never a generic one.

import 'package:editor/storage/media_saver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A test binding is required to talk to the mock binary messenger.
  TestWidgetsFlutterBinding.ensureInitialized();

  // The channel under test — the name must match media_saver.dart and
  // MainActivity.kt.
  const channel = MethodChannel('editor/media');

  // Where mock handlers are registered (and cleared after each test).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // The saver under test (stateless — one instance serves all tests).
  final saver = MediaSaver();

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('saveToGallery', () {
    test('returns the location the platform answers with', () async {
      // The mock Android side: records the call, answers a location.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return 'Movies/Editor/Editor_20261128_224501.mp4';
      });

      final location = await saver.saveToGallery(
        '/data/cache/editor_export_1.mp4',
        'Editor_20261128_224501.mp4',
      );

      // The platform's answer is passed through untouched.
      expect(location, 'Movies/Editor/Editor_20261128_224501.mp4');
      // ...and the call carried the right method and both arguments.
      expect(seenCall?.method, 'saveToGallery');
      expect(seenCall?.arguments['path'], '/data/cache/editor_export_1.mp4');
      expect(seenCall?.arguments['name'], 'Editor_20261128_224501.mp4');
    });

    test('a platform failure surfaces with its real message', () async {
      // The mock Android side fails the way MainActivity.kt does:
      // a PlatformException whose message is the real reason.
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SAVE_FAILED',
          message: 'The Gallery refused the new video entry',
        );
      });

      // The Dart side must throw, carrying that exact real message.
      await expectLater(
        saver.saveToGallery('/data/cache/x.mp4', 'Editor_x.mp4'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'The Gallery refused the new video entry',
          ),
        ),
      );
    });

    test('an empty platform answer is reported, not hidden', () async {
      // A platform that answers nothing usable must not look like
      // success — the user would hunt for a video that is not there.
      messenger.setMockMethodCallHandler(channel, (call) async => '');

      await expectLater(
        saver.saveToGallery('/data/cache/x.mp4', 'Editor_x.mp4'),
        throwsA(isA<MediaSaveException>()),
      );
    });
  });

  group('shareVideo', () {
    test('sends the path to the platform and completes', () async {
      // The mock Android side: records the call, answers success.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return null;
      });

      await saver.shareVideo('/data/cache/editor_export_1.mp4');

      // The chooser request carried the right method and the path.
      expect(seenCall?.method, 'shareVideo');
      expect(seenCall?.arguments['path'], '/data/cache/editor_export_1.mp4');
    });

    test('a platform failure surfaces with its real message', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SHARE_FAILED',
          message: 'Video file not found: /data/cache/gone.mp4',
        );
      });

      await expectLater(
        saver.shareVideo('/data/cache/gone.mp4'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'Video file not found: /data/cache/gone.mp4',
          ),
        ),
      );
    });
  });

  group('shareFile', () {
    test('calls the shareFile method with the file path', () async {
      // The mock Android side: records the call, answers success.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return null;
      });

      await saver.shareFile('/data/cache/editor-my-data.json');

      // The call carried the right method and the path argument —
      // the contract MainActivity.kt's shareFile handler expects.
      expect(seenCall?.method, 'shareFile');
      expect(seenCall?.arguments['path'], '/data/cache/editor-my-data.json');
    });

    test('a platform failure surfaces with its real message', () async {
      // The mock Android side fails the way MainActivity.kt does.
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SHARE_FAILED',
          message: 'File not found: /data/cache/gone.json',
        );
      });

      // The Dart side must throw, carrying that exact real message
      // (Download my data's fallback depends on seeing it).
      await expectLater(
        saver.shareFile('/data/cache/gone.json'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'File not found: /data/cache/gone.json',
          ),
        ),
      );
    });
  });

  group('saveImageToGallery', () {
    test('returns the location the platform answers with', () async {
      // The mock Android side: records the call, answers a location.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return 'Pictures/Editor/Editor_20261128_224501.jpg';
      });

      final location = await saver.saveImageToGallery(
        '/data/cache/editor_photo_1.jpg',
        'Editor_20261128_224501.jpg',
      );

      // The platform's answer is passed through untouched.
      expect(location, 'Pictures/Editor/Editor_20261128_224501.jpg');
      // ...and the call carried the right method and both arguments.
      expect(seenCall?.method, 'saveImageToGallery');
      expect(seenCall?.arguments['path'], '/data/cache/editor_photo_1.jpg');
      expect(seenCall?.arguments['name'], 'Editor_20261128_224501.jpg');
    });

    test('a platform failure surfaces with its real message', () async {
      // The mock Android side fails the way MainActivity.kt does:
      // a PlatformException whose message is the real reason.
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SAVE_FAILED',
          message: 'The Gallery refused the new photo entry',
        );
      });

      // The Dart side must throw, carrying that exact real message.
      await expectLater(
        saver.saveImageToGallery('/data/cache/x.jpg', 'Editor_x.jpg'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'The Gallery refused the new photo entry',
          ),
        ),
      );
    });

    test('an empty platform answer is reported, not hidden', () async {
      // A platform that answers nothing usable must not look like
      // success — the user would hunt for a photo that is not there.
      messenger.setMockMethodCallHandler(channel, (call) async => '');

      await expectLater(
        saver.saveImageToGallery('/data/cache/x.jpg', 'Editor_x.jpg'),
        throwsA(isA<MediaSaveException>()),
      );
    });
  });

  group('shareImage', () {
    test('sends the path to the platform and completes', () async {
      // The mock Android side: records the call, answers success.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return null;
      });

      await saver.shareImage('/data/cache/editor_photo_1.jpg');

      // The chooser request carried the right method and the path.
      expect(seenCall?.method, 'shareImage');
      expect(seenCall?.arguments['path'], '/data/cache/editor_photo_1.jpg');
    });

    test('a platform failure surfaces with its real message', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SHARE_FAILED',
          message: 'Photo file not found: /data/cache/gone.jpg',
        );
      });

      await expectLater(
        saver.shareImage('/data/cache/gone.jpg'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'Photo file not found: /data/cache/gone.jpg',
          ),
        ),
      );
    });
  });

  group('exportDisplayName', () {
    test('formats a date/time into the friendly export name', () {
      // 28 Nov 2026, 22:45:01 — the shape the Gallery album will show.
      expect(
        exportDisplayName(DateTime(2026, 11, 28, 22, 45, 1)),
        'Editor_20261128_224501.mp4',
      );
    });

    test('pads single-digit fields with leading zeros', () {
      // 5 Jan 2026, 09:05:03 — every field must stay two digits, so
      // names sort in order inside the album.
      expect(
        exportDisplayName(DateTime(2026, 1, 5, 9, 5, 3)),
        'Editor_20260105_090503.mp4',
      );
    });
  });

  group('imageDisplayName', () {
    test('formats a date/time into the friendly photo name', () {
      // The photo twin of the export name: same date maths, a
      // .jpg ending for the Pictures/Editor album.
      expect(
        imageDisplayName(DateTime(2026, 11, 28, 22, 45, 1)),
        'Editor_20261128_224501.jpg',
      );
      expect(
        imageDisplayName(DateTime(2026, 1, 5, 9, 5, 3)),
        'Editor_20260105_090503.jpg',
      );
    });
  });
}
