// update_service_test.dart — tests for the v2.0.1 fix: WHERE the
// update download lands.
//
// On the owner's phone the v1.1.0 app downloaded the update fine but
// the install failed with FileProvider's "Failed to find configured
// root that contains /data/data/com.sal.editor/code_cache/
// editor-update.apk" — because Dart's Directory.systemTemp is the
// app's code_cache on Android, which file_paths.xml does not cover.
// The fix: UpdateService asks the Android side (the editor/installer
// channel's cacheDirPath method) for the REAL cache directory and
// downloads there, falling back to Directory.systemTemp only when the
// channel cannot answer.
//
// These tests mock that channel with
// TestDefaultBinaryMessengerBinding and the HTTP layer with
// HttpOverrides (dart:io's seam for replacing HttpClient), then run
// the real downloadApk end to end and look at where the file landed.

import 'dart:async';
import 'dart:io';

import 'package:editor/updates/update_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Serves one fixed byte payload as the "APK" for every request.
class _FakeHttpOverrides extends HttpOverrides {
  // The bytes the fake server hands out.
  final List<int> bytes;

  _FakeHttpOverrides(this.bytes);

  // Every HttpClient() the code under test creates is the fake.
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _FakeHttpClient(bytes);
}

// Just enough HttpClient for downloadApk: getUrl + close, plus the
// connectionTimeout the service sets in a cascade. Every other member
// falls through to noSuchMethod and fails loudly if it is ever used.
class _FakeHttpClient implements HttpClient {
  // The payload the fake response will carry.
  final List<int> _bytes;

  _FakeHttpClient(this._bytes);

  // A plain field satisfies the interface's getter/setter pair.
  @override
  Duration? connectionTimeout;

  // The one request method downloadApk uses.
  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeHttpClientRequest(_bytes);

  // downloadApk closes the client when it is done; nothing to release.
  @override
  void close({bool force = false}) {}

  // Unstubbed members are a test bug, not a silent pass.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

// A request whose close() immediately answers with the fake response.
class _FakeHttpClientRequest implements HttpClientRequest {
  // The payload the fake response will carry.
  final List<int> _bytes;

  _FakeHttpClientRequest(this._bytes);

  // The only member downloadApk calls on the request.
  @override
  Future<HttpClientResponse> close() async =>
      _FakeHttpClientResponse(_bytes);

  // Unstubbed members are a test bug, not a silent pass.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

// A 200 response streaming the payload as a single chunk.
class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  // The payload this response streams.
  final List<int> _bytes;

  _FakeHttpClientResponse(this._bytes);

  // downloadApk only proceeds on HTTP 200.
  @override
  int get statusCode => HttpStatus.ok;

  // The announced size, which drives the progress callback's total.
  @override
  int get contentLength => _bytes.length;

  // Stream's one abstract member: hand the payload to the listener.
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  // Unstubbed members are a test bug, not a silent pass.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  // The channel mocking API needs the test binding to exist.
  TestWidgetsFlutterBinding.ensureInitialized();

  // The same channel name app_installer.dart and MainActivity.kt use.
  const channel = MethodChannel('editor/installer');

  // The messenger the mock handlers are registered on.
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  // A distinctive payload standing in for the downloaded APK.
  final apkBytes = List<int>.generate(4096, (i) => i % 251);

  tearDown(() {
    // Never leak a channel mock or HTTP override into another test.
    messenger.setMockMethodCallHandler(channel, null);
    HttpOverrides.global = null;
  });

  test('downloads into the cache dir the Android side reports', () async {
    // A stand-in for the phone's real cache directory.
    final fakeCache =
        await Directory.systemTemp.createTemp('editor_update_cache_');
    addTearDown(() => fakeCache.delete(recursive: true));

    // The Android side answers cacheDirPath with the fake cache dir;
    // any other method is not part of this flow.
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'cacheDirPath') return fakeCache.path;
      return null;
    });
    // The "server" serves the fake APK bytes.
    HttpOverrides.global = _FakeHttpOverrides(apkBytes);

    // Run the real download, remembering the last progress report.
    var lastReceived = -1;
    var lastTotal = -1;
    final file = await UpdateService().downloadApk(
      'https://example.com/app-release.apk',
      onProgress: (received, total) {
        lastReceived = received;
        lastTotal = total;
      },
    );

    // THE FIX: the file is in the reported cache dir (the folder
    // file_paths.xml covers), NOT in code_cache / systemTemp.
    expect(file.path, '${fakeCache.path}/editor-update.apk');
    // The bytes that arrived are the bytes the server sent.
    expect(await file.readAsBytes(), apkBytes);
    // Progress reached the full announced size.
    expect(lastReceived, apkBytes.length);
    expect(lastTotal, apkBytes.length);
  });

  test('falls back to the system temp dir when the channel fails',
      () async {
    // The Android side cannot answer (e.g. a non-Android platform):
    // the channel call raises, AppInstaller.cacheDirPath swallows it
    // into null, and the service must use Directory.systemTemp.
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'NO_CACHE_DIR',
        message: 'cache dir unavailable',
      );
    });
    // The "server" serves the fake APK bytes.
    HttpOverrides.global = _FakeHttpOverrides(apkBytes);

    // Run the real download into the fallback location.
    final file = await UpdateService().downloadApk(
      'https://example.com/app-release.apk',
      // Progress is not what this test checks; the counts are ignored.
      onProgress: (received, total) {},
    );
    // The fallback file is a real download in the shared temp dir;
    // remove it again so the test leaves nothing behind.
    addTearDown(() async {
      if (await file.exists()) await file.delete();
    });

    // The fallback location is exactly where the old code downloaded.
    expect(file.path, '${Directory.systemTemp.path}/editor-update.apk');
    // The download itself still worked end to end.
    expect(await file.readAsBytes(), apkBytes);
  });
}
