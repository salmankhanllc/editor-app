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

  group('findTikTokPackage', () {
    test('answers the global build when it is installed', () async {
      // The mock Android side: records every package it was asked
      // about, and reports the global TikTok build as installed.
      final asked = <String?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isPackageInstalled') {
          asked.add(call.arguments['package'] as String?);
          return call.arguments['package'] == 'com.zhiliaoapp.musically';
        }
        return null;
      });

      final found = await saver.findTikTokPackage();

      // The global build is the answer...
      expect(found, 'com.zhiliaoapp.musically');
      // ...and it was found on the FIRST ask — the regional build
      // is never queried once a build is installed.
      expect(asked, ['com.zhiliaoapp.musically']);
    });

    test('answers the regional build when only it is installed',
        () async {
      // The mock Android side: only the regional build is present.
      final asked = <String?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isPackageInstalled') {
          asked.add(call.arguments['package'] as String?);
          return call.arguments['package'] == 'com.ss.android.ugc.trill';
        }
        return null;
      });

      final found = await saver.findTikTokPackage();

      // The regional build is the answer, after both were asked
      // about in the preference order.
      expect(found, 'com.ss.android.ugc.trill');
      expect(asked, [
        'com.zhiliaoapp.musically',
        'com.ss.android.ugc.trill',
      ]);
    });

    test('answers null when no TikTok build is installed', () async {
      // The mock Android side: nothing is installed.
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isPackageInstalled') return false;
        return null;
      });

      expect(await saver.findTikTokPackage(), isNull);
    });

    test('answers null when no platform side is listening', () async {
      // No mock handler at all: the channel call fails with a
      // MissingPluginException, and the finder answers "none found"
      // instead of throwing — the caller falls back to the plain
      // share sheet (see the method's own comment).
      expect(await saver.findTikTokPackage(), isNull);
    });

    test('a platform failure surfaces with its real message', () async {
      // The mock Android side fails the check itself.
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'CHECK_FAILED',
          message: 'Package manager unavailable',
        );
      });

      await expectLater(
        saver.findTikTokPackage(),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'Package manager unavailable',
          ),
        ),
      );
    });
  });

  group('shareVideoToPackage', () {
    test('sends path and package, and passes a true answer through',
        () async {
      // The mock Android side: records the call, answers "started".
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return true;
      });

      final started = await saver.shareVideoToPackage(
        '/data/cache/editor_export_1.mp4',
        'com.zhiliaoapp.musically',
      );

      // The hand-over started...
      expect(started, isTrue);
      // ...and the call carried the right method and both arguments.
      expect(seenCall?.method, 'shareVideoToPackage');
      expect(seenCall?.arguments['path'], '/data/cache/editor_export_1.mp4');
      expect(seenCall?.arguments['package'], 'com.zhiliaoapp.musically');
    });

    test('a false answer passes through as false', () async {
      // The mock Android side could not start the target app (it
      // vanished after the check) — Dart must hear "not started"
      // so the caller falls back to the share sheet.
      messenger.setMockMethodCallHandler(channel, (call) async => false);

      final started = await saver.shareVideoToPackage(
        '/data/cache/editor_export_1.mp4',
        'com.zhiliaoapp.musically',
      );

      expect(started, isFalse);
    });

    test('a missing answer counts as not started, never as success',
        () async {
      // A platform that answers nothing must not look like TikTok
      // opened — the user would wait for a post that never began.
      messenger.setMockMethodCallHandler(channel, (call) async => null);

      final started = await saver.shareVideoToPackage(
        '/data/cache/editor_export_1.mp4',
        'com.zhiliaoapp.musically',
      );

      expect(started, isFalse);
    });

    test('a platform failure surfaces with its real message', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SHARE_FAILED',
          message: 'Video file not found: /data/cache/gone.mp4',
        );
      });

      await expectLater(
        saver.shareVideoToPackage(
          '/data/cache/gone.mp4',
          'com.zhiliaoapp.musically',
        ),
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

  group('galleryNameExists', () {
    test('asks the platform about the kind and name, and '
        'passes a yes through', () async {
      // The mock Android side: records the call, answers that
      // the name is taken.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return true;
      });

      final exists = await saver.galleryNameExists(
        kind: 'video',
        displayName: 'My Video.mp4',
      );

      expect(exists, isTrue);
      // The call carried the right method and both arguments.
      expect(seenCall?.method, 'galleryNameExists');
      expect(seenCall?.arguments['kind'], 'video');
      expect(seenCall?.arguments['name'], 'My Video.mp4');
    });

    test('a no from the platform passes through as false', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => false);

      expect(
        await saver.galleryNameExists(
          kind: 'image',
          displayName: 'Editor_20261201_223344.jpg',
        ),
        isFalse,
      );
    });

    test('a missing platform answer counts as not there', () async {
      // An older native side answers nothing usable (or the
      // method is unknown and the call answers null): the
      // probe must not fail the export over it.
      messenger.setMockMethodCallHandler(channel, (call) async => null);

      expect(
        await saver.galleryNameExists(
          kind: 'audio',
          displayName: 'Editor_Audio_20261201_223344.m4a',
        ),
        isFalse,
      );
    });

    test('a platform failure counts as not there, never throws',
        () async {
      // The probe is a question, not a delivery: its failure
      // answers "not there" and the save that follows reports
      // its own real outcome.
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'QUERY_FAILED',
          message: 'The Gallery could not be asked',
        );
      });

      expect(
        await saver.galleryNameExists(
          kind: 'video',
          displayName: 'My Video.mp4',
        ),
        isFalse,
      );
    });

    test('no platform side at all counts as not there', () async {
      // No mock handler: MissingPluginException — a desktop
      // build or a native side older than the probe.
      expect(
        await saver.galleryNameExists(
          kind: 'video',
          displayName: 'My Video.mp4',
        ),
        isFalse,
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

  group('shelf display names (wave 14)', () {
    // One fixed moment for all four names: 28 Nov 2026, 22:45:01.
    final when = DateTime(2026, 11, 28, 22, 45, 1);

    test('the GIF name keeps the plain shape with a .gif ending', () {
      expect(gifDisplayName(when), 'Editor_20261128_224501.gif');
    });

    test('the draft name carries the Draft word', () {
      // A half-size check render must never be mistaken for the
      // final video in the album.
      expect(draftDisplayName(when), 'Editor_Draft_20261128_224501.mp4');
    });

    test('the audio name carries the Audio word and .m4a', () {
      expect(audioDisplayName(when), 'Editor_Audio_20261128_224501.m4a');
    });

    test('the clip name carries the Clip word', () {
      expect(clipDisplayName(when), 'Editor_Clip_20261128_224501.mp4');
    });
  });

  group('saveGifToGallery', () {
    test('rides the image save method with the GIF name', () async {
      // The mock Android side: records the call, answers a location.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return 'Pictures/Editor/Editor_20261128_224501.gif';
      });

      final location = await saver.saveGifToGallery(
        '/data/cache/editor_gif_1.gif',
        'Editor_20261128_224501.gif',
      );

      // The platform's answer is passed through untouched...
      expect(location, 'Pictures/Editor/Editor_20261128_224501.gif');
      // ...and the call rode the IMAGE save (the Android side
      // files the .gif name under the GIF type, not JPEG).
      expect(seenCall?.method, 'saveImageToGallery');
      expect(seenCall?.arguments['path'], '/data/cache/editor_gif_1.gif');
      expect(seenCall?.arguments['name'], 'Editor_20261128_224501.gif');
    });

    test('a platform failure surfaces with its real message', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SAVE_FAILED',
          message: 'The Gallery refused the new photo entry',
        );
      });

      await expectLater(
        saver.saveGifToGallery('/data/cache/x.gif', 'Editor_x.gif'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'The Gallery refused the new photo entry',
          ),
        ),
      );
    });
  });

  group('saveAudioToGallery', () {
    test('returns the Music location the platform answers with',
        () async {
      // The mock Android side: records the call, answers a location.
      MethodCall? seenCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seenCall = call;
        return 'Music/Editor/Editor_Audio_20261128_224501.m4a';
      });

      final location = await saver.saveAudioToGallery(
        '/data/cache/editor_audio_1.m4a',
        'Editor_Audio_20261128_224501.m4a',
      );

      // The platform's answer is passed through untouched.
      expect(location, 'Music/Editor/Editor_Audio_20261128_224501.m4a');
      // ...and the call carried its own method and both arguments.
      expect(seenCall?.method, 'saveAudioToGallery');
      expect(seenCall?.arguments['path'], '/data/cache/editor_audio_1.m4a');
      expect(
        seenCall?.arguments['name'],
        'Editor_Audio_20261128_224501.m4a',
      );
    });

    test('a platform failure surfaces with its real message', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'SAVE_FAILED',
          message: 'The Music library refused the new audio entry',
        );
      });

      await expectLater(
        saver.saveAudioToGallery('/data/cache/x.m4a', 'Editor_Audio_x.m4a'),
        throwsA(
          isA<MediaSaveException>().having(
            (e) => e.message,
            'message',
            'The Music library refused the new audio entry',
          ),
        ),
      );
    });

    test('an empty platform answer is reported, not hidden', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => '');

      await expectLater(
        saver.saveAudioToGallery('/data/cache/x.m4a', 'Editor_Audio_x.m4a'),
        throwsA(isA<MediaSaveException>()),
      );
    });
  });
}
