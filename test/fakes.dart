// fakes.dart — test doubles shared by the store tests.
//
// MemoryKeyValueStore is the in-memory KeyValueStore the account
// and defaults stores are tested against: same contract as the
// SharedPreferences-backed production store, but the "storage" is
// a plain map the test can inspect (e.g. to prove no plain password
// is ever written).

import 'package:editor/account/key_value_store.dart';

// A KeyValueStore whose strings live in a public in-memory map.
class MemoryKeyValueStore implements KeyValueStore {
  // The stored strings, keyed exactly as the stores key them.
  final Map<String, String> data = {};

  @override
  Future<String?> getString(String key) async => data[key];

  @override
  Future<void> setString(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    data.remove(key);
  }
}
