// account_store_test.dart — unit tests for the local account store
// (Wave C), all against the in-memory fake: no platform storage is
// touched, so these run anywhere `flutter test` runs.

import 'package:editor/account/account_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  // A fresh fake + store per test: no state leaks between tests.
  late MemoryKeyValueStore kv;
  late AccountStore store;

  setUp(() {
    kv = MemoryKeyValueStore();
    store = AccountStore(kv);
  });

  test('sign up succeeds, sets the session, and currentUser round-trips',
      () async {
    // A clean sign-up returns no error.
    final error = await store.signUp('Sal Tester', 'sal@example.com',
        'secret123');
    expect(error, isNull);

    // The new account is signed in straight away, with its name and
    // (normalized) email intact.
    final user = await store.currentUser();
    expect(user, isNotNull);
    expect(user!.name, 'Sal Tester');
    expect(user.email, 'sal@example.com');
  });

  test('the stored JSON never contains the plain password', () async {
    // Sign up with a password whose characters cannot hide inside a
    // hex hash ("s", "r", "t" are not hex digits).
    await store.signUp('Sal Tester', 'sal@example.com', 'secret123');

    // The raw stored account list must not contain the password —
    // only the salt and the salted hash may be in there.
    final raw = kv.data['accounts.list'];
    expect(raw, isNotNull);
    expect(raw, isNot(contains('secret123')));
  });

  test('duplicate email is rejected, case-insensitively', () async {
    // First account, with a mixed-case email.
    expect(
      await store.signUp('First', 'User@Example.com', 'secret123'),
      isNull,
    );
    await store.signOut();

    // The same email in a different case is still the same account.
    final error =
        await store.signUp('Second', 'user@example.com', 'otherpass1');
    expect(error, 'An account with this email already exists');
  });

  test('sign in with the wrong password says so', () async {
    // An account exists; its owner signs out.
    await store.signUp('Sal Tester', 'sal@example.com', 'secret123');
    await store.signOut();

    // The right email with the wrong password is refused plainly,
    // and no session is started.
    final error = await store.signIn('sal@example.com', 'wrongpass');
    expect(error, 'Wrong password');
    expect(await store.currentUser(), isNull);
  });

  test('sign in with an unknown email says so', () async {
    // No accounts at all: any email is unknown.
    final error = await store.signIn('ghost@example.com', 'secret123');
    expect(error, 'No account found for this email');
  });

  test('sign in succeeds with the right password, any email case',
      () async {
    // Account created with a lower-case email, then signed out.
    await store.signUp('Sal Tester', 'sal@example.com', 'secret123');
    await store.signOut();
    expect(await store.currentUser(), isNull);

    // Signing in with a differently-cased email still finds it.
    final error = await store.signIn('SAL@Example.com', 'secret123');
    expect(error, isNull);
    expect((await store.currentUser())!.email, 'sal@example.com');
  });

  test('sign up rejects a short password', () async {
    // Five characters is under the six-character minimum.
    final error = await store.signUp('Sal Tester', 'sal@example.com',
        'abc12');
    expect(error, 'Password must be at least 6 characters');
    // And no account was created behind the refusal.
    expect(await store.currentUser(), isNull);
  });

  test('sign up rejects an email that does not look right', () async {
    // No @ at all — the classic typo shape.
    final error =
        await store.signUp('Sal Tester', 'sal.example.com', 'secret123');
    expect(error, 'That email does not look right');
  });

  test('sign up rejects an empty name', () async {
    // A name of only spaces trims to nothing.
    final error =
        await store.signUp('   ', 'sal@example.com', 'secret123');
    expect(error, 'Please enter your name');
  });

  test('sign out clears the session but keeps the account', () async {
    // Signed in by the sign-up.
    await store.signUp('Sal Tester', 'sal@example.com', 'secret123');
    expect(await store.currentUser(), isNotNull);

    // Sign out: nobody is signed in…
    await store.signOut();
    expect(await store.currentUser(), isNull);

    // …but the account itself survived: signing back in works.
    expect(await store.signIn('sal@example.com', 'secret123'), isNull);
    expect((await store.currentUser())!.name, 'Sal Tester');
  });
}
