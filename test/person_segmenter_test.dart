// person_segmenter_test.dart — WAVE 73: the Dart side of
// the "editor/cutout" platform channel (lib/engine/
// person_segmenter.dart), proven against a mock channel:
// the right method and arguments, the facts passed
// through untouched, a platform refusal surfacing with
// its code and its REAL message (LESSONS.md rule 3), and
// a missing native side named 'unavailable' — the code
// the bake aborts on.

import 'package:editor/engine/person_segmenter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // A test binding is required to talk to the mock binary
  // messenger.
  TestWidgetsFlutterBinding.ensureInitialized();

  // The channel under test — the name must match
  // person_segmenter.dart and MainActivity.kt.
  const channel = MethodChannel('editor/cutout');

  // Where mock handlers are registered (and cleared after
  // each test).
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // The segmenter under test, over the mocked channel.
  final segmenter = AppPersonSegmenter(channel: channel);

  tearDown(() {
    // Remove the mock so no handler leaks into the next test.
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('asks the native side to segment, with both paths', () async {
    // The mock Android side: records the call, answers
    // the mask's facts.
    MethodCall? seenCall;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seenCall = call;
      return {'width': 720, 'height': 404, 'personFraction': 0.42};
    });

    final info = await segmenter.segment(
      imagePath: '/work/frames/f0001.jpg',
      maskPath: '/work/masks/m0001.png',
    );

    // The ask: the segment method, both paths as named.
    expect(seenCall?.method, 'segment');
    expect(seenCall?.arguments, {
      'imagePath': '/work/frames/f0001.jpg',
      'maskPath': '/work/masks/m0001.png',
    });
    // The facts, passed through untouched.
    expect(info.width, 720);
    expect(info.height, 404);
    expect(info.personFraction, 0.42);
  });

  test('a platform refusal surfaces with its code and real words',
      () async {
    // The mock Android side refuses the way
    // PersonSegmenter.kt does: a named code, real words.
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'imageFailed',
        message: 'The frame could not be read: /work/frames/f0001.jpg',
      );
    });

    await expectLater(
      segmenter.segment(imagePath: '/x.jpg', maskPath: '/m.png'),
      throwsA(isA<SegmenterException>()
          .having((e) => e.code, 'code', 'imageFailed')
          .having(
            (e) => e.message,
            'message',
            'The frame could not be read: /work/frames/f0001.jpg',
          )),
    );
  });

  test('no native side at all is named unavailable', () async {
    // No handler registered: the channel has no native
    // side (a desktop build, an old APK).
    await expectLater(
      segmenter.segment(imagePath: '/x.jpg', maskPath: '/m.png'),
      throwsA(isA<SegmenterException>()
          .having((e) => e.code, 'code', 'unavailable')
          .having(
            (e) => e.message,
            'message',
            contains('not available on this device'),
          )),
    );
  });

  test('an incomplete answer is a named failure, not a guess',
      () async {
    // The mock answers without the person share: the Dart
    // side must refuse rather than invent a number.
    messenger.setMockMethodCallHandler(channel, (call) async {
      return {'width': 720, 'height': 404};
    });

    await expectLater(
      segmenter.segment(imagePath: '/x.jpg', maskPath: '/m.png'),
      throwsA(isA<SegmenterException>().having(
        (e) => e.code,
        'code',
        'segmenterFailed',
      )),
    );
  });
}
