// settings_screen.dart — the Settings screen (Wave C).
//
// Three sections, in plain words, on one scrolling page (a settings
// page MAY scroll — the no-scroll rule is for the editor itself):
//
//   1. ACCOUNT — local sign up / sign in. Accounts live on this
//      phone only (see account/account_store.dart); the section
//      says so under itself so nobody expects a cloud account.
//   2. DEFAULTS — the video size and quality NEW projects start
//      with. Saved on every tap; the project already open is not
//      touched (the Size / Quality tools do that).
//   3. APP — the installed version (from the build config, never
//      typed by hand — LESSONS.md rule 4) and a button into the
//      Updates screen.
//
// Refusals from the account store are shown exactly as the store
// worded them, in red — the real reason, never a generic "failed"
// (rule 3). Buttons are big (56 high) like the rest of the app.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account/account_store.dart';
import '../models/project.dart';
import '../settings/editor_defaults.dart';
import '../updates/update_service.dart';
import 'updates_screen.dart';

// Which account form is open under the section's entry buttons
// (none = the buttons themselves are showing).
enum _AccountForm { none, signIn, create }

class SettingsScreen extends StatefulWidget {
  // The account store this screen signs in / up / out through.
  final AccountStore accountStore;

  // The store this screen reads and saves the defaults through.
  final DefaultsStore defaultsStore;

  const SettingsScreen({
    super.key,
    required this.accountStore,
    required this.defaultsStore,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Reads the installed version for the App section.
  final UpdateService _updateService = UpdateService();

  // The signed-in account (null = signed out), once loaded.
  Account? _account;

  // True until the first currentUser() answer comes back.
  bool _accountLoading = true;

  // The account form currently open (none = entry buttons showing).
  _AccountForm _form = _AccountForm.none;

  // True while a sign-in / sign-up call is in flight.
  bool _formBusy = false;

  // The store's refusal for the last submit, shown in red under the
  // form ('' = nothing to show).
  String _formError = '';

  // Whether the password field shows its text (the eye toggle).
  bool _passwordVisible = false;

  // The form's three field controllers.
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  // The defaults as loaded from (and saved to) the store; starts at
  // the fallback pair so the section can paint before the read lands.
  EditorDefaults _defaults = EditorDefaults.fallback;

  // The installed version's label, e.g. "1.1.0 (build 2)" ('' until
  // read — the line shows "…" meanwhile).
  String _versionLabel = '';

  @override
  void initState() {
    super.initState();
    // Load all three sections' facts in parallel; each lands with
    // its own setState when ready.
    _loadAccount();
    _loadDefaults();
    _loadVersion();
  }

  @override
  void dispose() {
    // Release the form's field controllers.
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // Reads who is signed in (if anyone) for the Account section.
  Future<void> _loadAccount() async {
    // Ask the store for the session's account.
    final account = await widget.accountStore.currentUser();
    if (!mounted) return;
    setState(() {
      _account = account;
      _accountLoading = false;
    });
  }

  // Reads the saved defaults for the Defaults section.
  Future<void> _loadDefaults() async {
    // Ask the store (fallbacks come back for anything unsaved).
    final defaults = await widget.defaultsStore.load();
    if (!mounted) return;
    setState(() => _defaults = defaults);
  }

  // Reads the installed version for the App section.
  Future<void> _loadVersion() async {
    try {
      // From the build config via package_info_plus (rule 4).
      final current = await _updateService.currentVersion();
      if (!mounted) return;
      setState(() => _versionLabel = current.label);
    } catch (_) {
      // The version line is decoration; if the platform cannot
      // answer, the section still works — the line just stays "…".
    }
  }

  // Opens one of the account forms, clearing the last refusal and
  // the password (an email typed for one form is worth keeping).
  void _openForm(_AccountForm form) {
    setState(() {
      _form = form;
      _formError = '';
      _passwordController.clear();
      _passwordVisible = false;
    });
  }

  // Closes the open form, back to the entry buttons.
  void _closeForm() {
    setState(() {
      _form = _AccountForm.none;
      _formError = '';
    });
  }

  // Submits the open form: sign-in or sign-up, per which is open.
  // Success closes the form and refreshes the section to the
  // signed-in view; a refusal stays on the form, in red, in the
  // store's own words.
  Future<void> _submitForm() async {
    setState(() {
      _formBusy = true;
      _formError = '';
    });
    // The store call matching the open form.
    final error = _form == _AccountForm.create
        ? await widget.accountStore.signUp(
            _nameController.text,
            _emailController.text,
            _passwordController.text,
          )
        : await widget.accountStore.signIn(
            _emailController.text,
            _passwordController.text,
          );
    if (!mounted) return;
    if (error != null) {
      // Refused: stay on the form and show the real reason.
      setState(() {
        _formBusy = false;
        _formError = error;
      });
      return;
    }
    // Signed in: reload the account, close the form, clear the
    // password field (the email stays for next time).
    final account = await widget.accountStore.currentUser();
    if (!mounted) return;
    setState(() {
      _formBusy = false;
      _form = _AccountForm.none;
      _account = account;
      _passwordController.clear();
    });
  }

  // Signs out and returns the section to its entry buttons.
  Future<void> _signOut() async {
    await widget.accountStore.signOut();
    if (!mounted) return;
    setState(() {
      _account = null;
      _form = _AccountForm.none;
      _formError = '';
    });
  }

  // Saves a changed Defaults choice. The tap updates the section at
  // once; the save runs behind it (there is no Save button to
  // forget — one tap applies, like the editor's own panels).
  void _changeDefaults(EditorDefaults next) {
    setState(() => _defaults = next);
    unawaited(widget.defaultsStore.save(next));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---- Account ----
          _sectionHeader('Account'),
          _buildAccountSection(),
          // The honesty note, always under the section: this is a
          // local account, not a cloud one.
          const SizedBox(height: 8),
          const Text(
            'Your account stays on this phone for now.',
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          // ---- Defaults ----
          _sectionHeader('Defaults'),
          _buildDefaultsSection(),
          const SizedBox(height: 24),
          // ---- App ----
          _sectionHeader('App'),
          _buildAppSection(),
        ],
      ),
    );
  }

  // A section's title, in the app's title style.
  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
  }

  // The Account section's body, per who is signed in and whether a
  // form is open: loading line / signed-in card / entry buttons /
  // the open form.
  Widget _buildAccountSection() {
    // Still reading the session: one quiet line, no flicker of the
    // signed-out buttons.
    if (_accountLoading) {
      return const Text(
        'Checking your account…',
        style: TextStyle(fontSize: 16),
      );
    }
    // Signed in: who, and the way out.
    final account = _account;
    if (account != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The greeting line, with the name from sign-up.
          Text(
            'Signed in as ${account.name}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          // The account's email under the name.
          Text(account.email, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          // Sign out: big and obvious, like every main action here.
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              onPressed: _signOut,
              icon: const Icon(Icons.logout, size: 28),
              label: const Text(
                'Sign out',
                style: TextStyle(fontSize: 20),
              ),
            ),
          ),
        ],
      );
    }
    // Signed out with a form open: the form itself.
    if (_form != _AccountForm.none) return _buildAccountForm();
    // Signed out, no form: the two big entry buttons.
    return Column(
      children: [
        // Sign in — the returning user's door.
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton.icon(
            onPressed: () => _openForm(_AccountForm.signIn),
            icon: const Icon(Icons.login, size: 28),
            label: const Text('Sign in', style: TextStyle(fontSize: 20)),
          ),
        ),
        const SizedBox(height: 12),
        // Create account — the new user's door.
        SizedBox(
          width: double.infinity,
          height: 56,
          child: OutlinedButton.icon(
            onPressed: () => _openForm(_AccountForm.create),
            icon: const Icon(Icons.person_add, size: 28),
            label: const Text(
              'Create account',
              style: TextStyle(fontSize: 20),
            ),
          ),
        ),
      ],
    );
  }

  // The sign-in / create-account form. The name field exists only on
  // create; the submit button carries the form's own name.
  Widget _buildAccountForm() {
    // True when this is the create form (name field + wording).
    final creating = _form == _AccountForm.create;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Name — create only: sign-in does not need it.
        if (creating) ...[
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Name'),
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 12),
        ],
        // Email — both forms.
        TextField(
          controller: _emailController,
          decoration: const InputDecoration(labelText: 'Email'),
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 12),
        // Password — obscured, with the show/hide eye.
        TextField(
          controller: _passwordController,
          decoration: InputDecoration(
            labelText: 'Password',
            suffixIcon: IconButton(
              icon: Icon(
                _passwordVisible ? Icons.visibility_off : Icons.visibility,
              ),
              tooltip: _passwordVisible ? 'Hide password' : 'Show password',
              onPressed: () =>
                  setState(() => _passwordVisible = !_passwordVisible),
            ),
          ),
          obscureText: !_passwordVisible,
        ),
        // Create form only: the one password rule, stated before
        // the user can break it — otherwise it is learned from the
        // refusal after submitting. (On sign-in the rule is not the
        // user's to satisfy, so it stays hidden there.)
        if (creating) ...[
          const SizedBox(height: 8),
          const Text(
            'Use at least 6 characters',
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
        ],
        // The store's refusal, in red, in its own words.
        if (_formError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            _formError,
            style: TextStyle(fontSize: 16, color: Colors.red.shade300),
          ),
        ],
        const SizedBox(height: 16),
        // Submit — the form's own action, big like every main action.
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            onPressed: _formBusy ? null : _submitForm,
            child: Text(
              _formBusy
                  ? 'Please wait…'
                  : creating
                      ? 'Create account'
                      : 'Sign in',
              style: const TextStyle(fontSize: 20),
            ),
          ),
        ),
        // Back — returns to the two entry buttons.
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _formBusy ? null : _closeForm,
            child: const Text('Back', style: TextStyle(fontSize: 16)),
          ),
        ),
      ],
    );
  }

  // The Defaults section: the two choices as segmented buttons (the
  // same control the editor's Size / Quality panels use), saved on
  // every tap.
  Widget _buildDefaultsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // What these choices govern, in one plain sentence.
        const Text(
          'New projects start with these choices.',
          style: TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 16),
        // The size choice's label.
        const Text('Default video size', style: TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        // The four canvas shapes, labelled the way beginners say them.
        SegmentedButton<CanvasPreset>(
          segments: const [
            ButtonSegment(value: CanvasPreset.portrait916, label: Text('9:16')),
            ButtonSegment(
                value: CanvasPreset.landscape169, label: Text('16:9')),
            ButtonSegment(value: CanvasPreset.square11, label: Text('1:1')),
            ButtonSegment(
                value: CanvasPreset.original, label: Text('Original')),
          ],
          selected: {_defaults.canvas},
          onSelectionChanged: (s) => _changeDefaults(
            EditorDefaults(canvas: s.first, quality: _defaults.quality),
          ),
        ),
        const SizedBox(height: 16),
        // The quality choice's label.
        const Text('Default quality', style: TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        // 720p (smaller file) or 1080p (sharper) — one tap applies.
        SegmentedButton<ExportQuality>(
          segments: const [
            ButtonSegment(value: ExportQuality.p720, label: Text('720p')),
            ButtonSegment(value: ExportQuality.p1080, label: Text('1080p')),
          ],
          selected: {_defaults.quality},
          onSelectionChanged: (s) => _changeDefaults(
            EditorDefaults(canvas: _defaults.canvas, quality: s.first),
          ),
        ),
        const SizedBox(height: 8),
        // What the two numbers mean, in plain words — the same line
        // the editor's own Quality panel shows.
        const Text(
          '720p makes a smaller file. 1080p is sharper.',
          style: TextStyle(fontSize: 14, color: Colors.grey),
        ),
      ],
    );
  }

  // The App section: the version line and the way into Updates.
  Widget _buildAppSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The installed version — read from the build config, never
        // typed by hand (rule 4). "…" until the answer lands.
        Text(
          _versionLabel.isEmpty ? 'Version: …' : 'Version: $_versionLabel',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        // Updates — the same screen the header's Updates button opens.
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const UpdatesScreen()),
            ),
            icon: const Icon(Icons.system_update, size: 28),
            label: const Text('Updates', style: TextStyle(fontSize: 20)),
          ),
        ),
      ],
    );
  }
}
