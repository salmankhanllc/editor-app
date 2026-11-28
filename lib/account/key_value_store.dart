// key_value_store.dart — a tiny string key-value storage abstraction.
//
// The account store and the defaults store both need to save small
// strings ("the accounts JSON", "the session email", "the default
// size") and read them back later — including after the app restarts.
// Hiding that behind this three-method interface keeps the stores'
// logic unit-testable: tests hand them an in-memory fake, the real
// app hands them the SharedPreferences-backed implementation below.

import 'package:shared_preferences/shared_preferences.dart';

// The storage contract: save a string under a key, read it back,
// remove it. A missing key reads as null.
abstract class KeyValueStore {
  // Returns the string saved under [key], or null when absent.
  Future<String?> getString(String key);

  // Saves [value] under [key], replacing whatever was there.
  Future<void> setString(String key, String value);

  // Removes whatever is saved under [key] (absent key = no-op).
  Future<void> remove(String key);
}

// The production store: strings live in the platform's
// SharedPreferences, so they survive app restarts on the phone.
class SharedPreferencesKeyValueStore implements KeyValueStore {
  // The one SharedPreferences instance, fetched lazily on first use
  // and then cached — getInstance() is itself cached by the plugin,
  // but asking once keeps every call cheap.
  Future<SharedPreferences>? _prefs;

  // The shared accessor every method goes through.
  Future<SharedPreferences> get _store =>
      _prefs ??= SharedPreferences.getInstance();

  @override
  Future<String?> getString(String key) async {
    // Wait for the platform store, then read the key (null = absent).
    final prefs = await _store;
    return prefs.getString(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    // Wait for the platform store, then write the key.
    final prefs = await _store;
    await prefs.setString(key, value);
  }

  @override
  Future<void> remove(String key) async {
    // Wait for the platform store, then drop the key.
    final prefs = await _store;
    await prefs.remove(key);
  }
}
