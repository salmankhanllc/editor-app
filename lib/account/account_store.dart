// account_store.dart — local accounts: sign up, sign in, sign out.
//
// Accounts live ON THIS PHONE ONLY (the Settings screen says so in
// plain words: "Your account stays on this phone for now"). There is
// no server: the account list is one JSON string in the key-value
// store, and the "session" is just the signed-in email saved under a
// second key — absent key = signed out.
//
// Passwords are NEVER stored. Each account keeps a random salt and
// the SHA-256 hash of (salt + password); signing in re-hashes the
// typed password with the stored salt and compares hashes. Reading
// the stored JSON therefore reveals no password (rule: the plain
// password exists only in the user's fingers and the form field).
//
// Every method that can refuse returns null on success or a
// PLAIN-WORDS error string on refusal, so the screen shows the user
// the real reason — never a generic "failed" (LESSONS.md rule 3).

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'key_value_store.dart';

// The public face of an account: what the UI may show. Deliberately
// has no salt or hash — screens never need them.
class Account {
  // The display name the user gave at sign-up.
  final String name;

  // The account's email, stored trimmed and lower-cased.
  final String email;

  const Account({required this.name, required this.email});
}

// One stored account record, exactly as it sits in the JSON list:
// the public facts plus the salt and the salted password hash.
class _StoredAccount {
  // Display name (trimmed at sign-up).
  final String name;

  // Email, trimmed and lower-cased (the comparison form).
  final String email;

  // Per-account random salt, hex-encoded.
  final String salt;

  // sha256(salt + password), hex-encoded. Never the password itself.
  final String passwordHash;

  const _StoredAccount({
    required this.name,
    required this.email,
    required this.salt,
    required this.passwordHash,
  });

  // This record as a JSON map, for the stored list.
  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'salt': salt,
        'passwordHash': passwordHash,
      };

  // A record back from its JSON map. Missing/wrong-typed fields read
  // as empty strings, so one damaged record can never crash the list.
  factory _StoredAccount.fromJson(Map<String, dynamic> json) {
    return _StoredAccount(
      name: json['name'] is String ? json['name'] as String : '',
      email: json['email'] is String ? json['email'] as String : '',
      salt: json['salt'] is String ? json['salt'] as String : '',
      passwordHash:
          json['passwordHash'] is String ? json['passwordHash'] as String : '',
    );
  }
}

// Sign up / sign in / session logic over a KeyValueStore.
class AccountStore {
  // The key-value store the accounts and the session live in.
  final KeyValueStore _kv;

  AccountStore(this._kv);

  // Key of the JSON account list, and of the session email.
  static const String _accountsKey = 'accounts.list';
  static const String _sessionKey = 'accounts.sessionEmail';

  // The email shape check: something, an @, something, a dot,
  // something — and no spaces anywhere. Deliberately simple: this is
  // a "does it look right" guard against typos, not a full RFC parse.
  static final RegExp _emailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  // The one comparison form of an email: trimmed and lower-cased, so
  // "Sal@Example.com " and "sal@example.com" are the same account.
  static String _normalizeEmail(String email) => email.trim().toLowerCase();

  // The stored hash of a password under a salt: sha256 of the two
  // joined, hex-encoded. The same function at sign-up and sign-in is
  // what makes the comparison honest.
  static String _hash(String salt, String password) =>
      sha256.convert(utf8.encode(salt + password)).toString();

  // A fresh random salt: 16 bytes from the secure random source,
  // hex-encoded (32 characters).
  static String _newSalt() {
    // The platform's cryptographically secure random generator.
    final random = Random.secure();
    // Sixteen random bytes, each rendered as two hex digits.
    return List.generate(16, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  // Reads the whole account list from the store. A missing or damaged
  // JSON string reads as an empty list — a fresh phone simply has no
  // accounts yet, and damage must never lock the user out of sign-up.
  Future<List<_StoredAccount>> _loadAccounts() async {
    // The raw JSON string (null on a fresh install).
    final raw = await _kv.getString(_accountsKey);
    if (raw == null) return [];
    try {
      // The list must be a JSON array of objects; anything else is
      // treated as "no accounts" rather than an exception.
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(_StoredAccount.fromJson)
          .toList();
    } on FormatException {
      return [];
    }
  }

  // Writes the whole account list back as one JSON string.
  Future<void> _saveAccounts(List<_StoredAccount> accounts) async {
    // Encode each record, then the list itself.
    final raw = jsonEncode(accounts.map((a) => a.toJson()).toList());
    await _kv.setString(_accountsKey, raw);
  }

  // Finds the stored record for an already-normalized email, or null.
  _StoredAccount? _find(List<_StoredAccount> accounts, String email) {
    for (final account in accounts) {
      if (account.email == email) return account;
    }
    return null;
  }

  // The account signed in right now, or null when signed out (or when
  // the session points at an account that no longer exists).
  Future<Account?> currentUser() async {
    // The session is just the saved email; absent = signed out.
    final email = await _kv.getString(_sessionKey);
    if (email == null) return null;
    // Look the record up so the UI gets the name as well.
    final stored = _find(await _loadAccounts(), email);
    if (stored == null) return null;
    return Account(name: stored.name, email: stored.email);
  }

  // Creates an account and signs in with it.
  //
  // Returns null on success, or the plain-words reason it refused:
  // a missing name, a malformed email, a too-short password, or an
  // email that already has an account.
  Future<String?> signUp(String name, String email, String password) async {
    // The name is required — it is how the app greets the user.
    final cleanName = name.trim();
    if (cleanName.isEmpty) return 'Please enter your name';
    // The email must at least look like an email.
    final cleanEmail = _normalizeEmail(email);
    if (!_emailShape.hasMatch(cleanEmail)) {
      return 'That email does not look right';
    }
    // A minimum length keeps the hash guard meaningful. The password
    // itself is NOT trimmed — spaces in a password are the user's.
    if (password.length < 6) {
      return 'Password must be at least 6 characters';
    }
    // One account per email, compared case-insensitively.
    final accounts = await _loadAccounts();
    if (_find(accounts, cleanEmail) != null) {
      return 'An account with this email already exists';
    }
    // Salt + hash; the plain password goes nowhere near the store.
    final salt = _newSalt();
    accounts.add(_StoredAccount(
      name: cleanName,
      email: cleanEmail,
      salt: salt,
      passwordHash: _hash(salt, password),
    ));
    await _saveAccounts(accounts);
    // A fresh account starts signed in.
    await _kv.setString(_sessionKey, cleanEmail);
    return null;
  }

  // Signs in with an existing account.
  //
  // Returns null on success, or "No account found for this email" /
  // "Wrong password" — said plainly, so the user knows which half to
  // fix (this is a local-only account, so naming the reason is safe).
  Future<String?> signIn(String email, String password) async {
    // Compare in the normalized form, like sign-up stored it.
    final cleanEmail = _normalizeEmail(email);
    final stored = _find(await _loadAccounts(), cleanEmail);
    if (stored == null) return 'No account found for this email';
    // Re-hash the typed password with the account's own salt.
    if (_hash(stored.salt, password) != stored.passwordHash) {
      return 'Wrong password';
    }
    // Success: the session is the account's email.
    await _kv.setString(_sessionKey, stored.email);
    return null;
  }

  // Signs out: the session key goes away; the accounts stay, so the
  // user can sign back in.
  Future<void> signOut() async {
    await _kv.remove(_sessionKey);
  }

  // Changes the signed-in account's display name (Settings →
  // Account → Edit name). The email — the account's identity — does
  // not change, so the session stays valid.
  //
  // Returns null on success, or the plain-words reason it refused:
  // nobody signed in, or an empty name.
  Future<String?> updateName(String newName) async {
    // The session's account must exist to be renamed.
    final email = await _kv.getString(_sessionKey);
    if (email == null) return 'You are not signed in';
    // The name is required — it is how the app greets the user.
    final cleanName = newName.trim();
    if (cleanName.isEmpty) return 'Please enter your name';
    // Rewrite the one record, keeping its salt and hash untouched.
    final accounts = await _loadAccounts();
    final index = accounts.indexWhere((a) => a.email == email);
    if (index < 0) return 'You are not signed in';
    final old = accounts[index];
    accounts[index] = _StoredAccount(
      name: cleanName,
      email: old.email,
      salt: old.salt,
      passwordHash: old.passwordHash,
    );
    await _saveAccounts(accounts);
    return null;
  }

  // Changes the signed-in account's password (Settings → Account →
  // Change password). The CURRENT password must be given and must
  // match — nobody can change the password just by holding the
  // unlocked phone — and the new one gets a FRESH salt + hash, so
  // the old hash is gone from storage entirely.
  //
  // Returns null on success, or the plain-words reason it refused:
  // nobody signed in, the current password is wrong, or the new
  // password is too short.
  Future<String?> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    // The session's account must exist to be re-keyed.
    final email = await _kv.getString(_sessionKey);
    if (email == null) return 'You are not signed in';
    final accounts = await _loadAccounts();
    final index = accounts.indexWhere((a) => a.email == email);
    if (index < 0) return 'You are not signed in';
    final stored = accounts[index];
    // Verify the current password against the stored hash, exactly
    // like sign-in does.
    if (_hash(stored.salt, currentPassword) != stored.passwordHash) {
      return 'Your current password is wrong';
    }
    // The same minimum length as sign-up.
    if (newPassword.length < 6) {
      return 'Password must be at least 6 characters';
    }
    // Fresh salt + hash for the new password; name/email unchanged.
    final salt = _newSalt();
    accounts[index] = _StoredAccount(
      name: stored.name,
      email: stored.email,
      salt: salt,
      passwordHash: _hash(salt, newPassword),
    );
    await _saveAccounts(accounts);
    return null;
  }

  // Deletes the signed-in account from THIS PHONE (Settings →
  // Account → Delete account): its record leaves the stored list
  // and the session ends, so the user comes back signed out. Other
  // accounts on the phone are untouched. A no-op when signed out.
  Future<void> deleteCurrentAccount() async {
    // The session's email names the record to remove.
    final email = await _kv.getString(_sessionKey);
    if (email == null) return;
    // Drop just that record from the list and save the rest back.
    final accounts = await _loadAccounts();
    accounts.removeWhere((a) => a.email == email);
    await _saveAccounts(accounts);
    // Deleting the account also ends its session.
    await _kv.remove(_sessionKey);
  }
}
