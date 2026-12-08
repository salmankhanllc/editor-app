// settings_screen.dart — the Settings screen: six sections on one
// scrolling page (a settings page MAY scroll — the no-scroll rule
// is for the editor itself). The structure follows the merged
// CapCut + Instagram Edits research (SETTINGS-RESEARCH.md), with
// the owner's hard rule on top: EVERY row is real — a row that
// changes nothing is forbidden, so anything this app cannot truly
// do (cloud accounts, languages it has no words for, a support
// inbox that does not exist) is simply not here.
//
//   1. ACCOUNT — local sign up / sign in / sign out, plus for a
//      signed-in user: edit name, change password, download my
//      data, delete account. Accounts live on this phone only
//      (account/account_store.dart); the section says so under
//      itself so nobody expects a cloud account.
//   2. EDITING DEFAULTS — the auto-save switch that genuinely
//      gates the project store's writes, and the Tool line row
//      (wave 41): which tools stand in the video editor's
//      bottom line, and their order, arranged on its own page.
//      The video size and quality a project uses are NOT chosen
//      here: they live in the editor's own Size / Quality tools,
//      per project (the owner's call, 2026-11-29 — Settings must
//      not duplicate them). The stored defaults still seed every
//      new project exactly as before; this screen simply no
//      longer edits the size/quality half of them.
//   3. APPEARANCE — the accent colour: the whole theme grows from
//      this one seed, so picking one re-themes the app at once
//      (via the callback into the app root) and persists.
//   4. STORAGE — the thumbnail cache's real size on its Clear
//      cache row (CapCut's pattern), a confirm dialog that
//      promises projects are NOT deleted, and a Saved projects
//      row reporting the project LIBRARY truthfully (how many
//      projects, how much room together). There is deliberately
//      no delete on this row: deleting lives on the Library tab,
//      per project, behind a dialog that names the project.
//   5. HELP & SUPPORT — a Beginner's Guide and an FAQ written for
//      THIS app, What's New (the release notes the updater already
//      carries), and the "Where do my videos go?" answer.
//   6. ABOUT & LEGAL — the version (from the build config, never
//      typed by hand — LESSONS.md rule 4), the app's ONE Updates
//      entry, and Terms and Policies (Terms, Privacy, third-party
//      notices).
//
// Refusals from the account store are shown exactly as the store
// worded them, in red — the real reason, never a generic "failed"
// (rule 3). Buttons are big (56 high) like the rest of the app.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../account/account_store.dart';
import '../account/data_export.dart';
import '../engine/ai_moments.dart';
import '../settings/editor_defaults.dart';
import '../storage/brand_store.dart';
import '../storage/cache_store.dart';
import '../storage/logo_store.dart';
import '../storage/media_saver.dart';
import '../storage/my_sounds_store.dart';
import '../storage/project_library.dart';
import '../updates/update_manifest.dart';
import '../updates/update_service.dart';
import 'brand_screen.dart';
import 'app_theme.dart';
import 'design_widgets.dart';
import 'help_center_screen.dart';
import 'legal_screen.dart';
import 'updates_screen.dart';
import 'whats_new_screen.dart';

// Which account form is open under the section (none = the
// section's normal view is showing).
enum _AccountForm { none, signIn, create, editName, changePassword }

class SettingsScreen extends StatefulWidget {
  // The account store this screen signs in / up / out through.
  final AccountStore accountStore;

  // The store this screen reads and saves the defaults through.
  final DefaultsStore defaultsStore;

  // The project library, used by the Storage section (the saved
  // projects' count + total size) and by Download my data (the
  // projects summary). The app passes the real one; tests may
  // pass one over a fake store, or none — the saved-projects row
  // then simply reads as empty.
  final ProjectLibrary? projectLibrary;

  // Measures and clears the thumbnail cache for the Storage
  // section. Defaults to the real cache folder.
  final CacheStore cacheStore;

  // Called with the new accent colour (ARGB) when the user picks
  // one, so the app root can rebuild its theme at once. Null = the
  // pick is only persisted (it then applies at the next start).
  final void Function(int argb)? onAccentChanged;

  // Loads the newest release's manifest for What's New. Null = the
  // update service is asked (and any failure reads as "no notes").
  final ManifestLoader? manifestLoader;

  // The My Brand kit store, for the About & legal section's My
  // Brand row. The app's two Settings doors (the shell and the
  // editor) both pass one over the shared string store; null =
  // no kit wired here, and the row is simply absent (a Settings
  // screen without a kit must never invent one over the wrong
  // store).
  final BrandStore? brandStore;

  // The logo importer the My Brand screen uses. Null = the real
  // app-storage importer (the Brand screen's own default).
  final LogoStore? logoStore;

  // The My Sounds shelf the My Brand screen's default music
  // pick reads (wave 84). Both Settings doors pass the app's
  // own shelf; null = the Brand screen shows the kit's track
  // without a pick (a Settings screen must never invent a
  // shelf over the wrong strings — the brandStore habit).
  final MySoundsStore? mySoundsStore;

  // The AI key's store and picker (wave 92): the
  // "AI key (optional)" section stands only when
  // both are handed in — a Settings screen without
  // them shows no AI section at all (the section
  // must never invent a store over the wrong
  // strings, the brandStore habit again). Exactly
  // ONE key lives in the store: no list, no
  // rotation, by design.
  final AiKeyStore? aiKeyStore;
  final MomentAi? ai;

  const SettingsScreen({
    super.key,
    required this.accountStore,
    required this.defaultsStore,
    this.projectLibrary,
    this.cacheStore = const CacheStore(),
    this.onAccentChanged,
    this.manifestLoader,
    this.brandStore,
    this.logoStore,
    this.mySoundsStore,
    this.aiKeyStore,
    this.ai,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Reads the installed version and (for What's New) the manifest.
  final UpdateService _updateService = UpdateService();

  // Hands files to the share sheet (Download my data).
  final MediaSaver _mediaSaver = MediaSaver();

  // The signed-in account (null = signed out), once loaded.
  Account? _account;

  // True until the first currentUser() answer comes back.
  bool _accountLoading = true;

  // The account form currently open (none = normal view showing).
  _AccountForm _form = _AccountForm.none;

  // True while an account call is in flight.
  bool _formBusy = false;

  // The store's refusal for the last submit, shown in red under
  // the form ('' = nothing to show).
  String _formError = '';

  // A plain confirmation line under the signed-in card (e.g. after
  // a data download), '' = nothing to show.
  String _accountMessage = '';

  // Whether the password fields show their text (the eye toggle).
  bool _passwordVisible = false;

  // The forms' field controllers. Name/email/password serve the
  // sign-in and create forms; name also serves Edit name; the two
  // extra password controllers serve Change password.
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _currentPasswordController =
      TextEditingController();
  final TextEditingController _newPasswordController =
      TextEditingController();

  // The defaults as loaded from (and saved to) the store; starts at
  // the fallback set so the sections can paint before the read lands.
  EditorDefaults _defaults = EditorDefaults.fallback;

  // The installed version's label, e.g. "2.0.1 (build 4)" ('' until
  // read — the line shows "…" meanwhile).
  String _versionLabel = '';

  // The thumbnail cache's size in bytes (null = still measuring).
  int? _cacheBytes;

  // How many projects the library holds (null = still counting;
  // 0 = an empty library, or no library was handed in).
  int? _projectCount;

  // The saved projects' total size in bytes (null = still
  // measuring; 0 = nothing saved, or no library was handed in).
  int? _projectBytes;

  // The AI key field's controller (wave 92) and the
  // section's outcome line ('' = nothing to show
  // yet) + whether a save/test is in flight.
  final TextEditingController _aiKeyController = TextEditingController();
  String _aiKeyNote = '';
  bool _aiKeyBusy = false;

  @override
  void initState() {
    super.initState();
    // Load every section's facts in parallel; each lands with its
    // own setState when ready.
    _loadAccount();
    _loadDefaults();
    _loadVersion();
    _loadStorage();
    _loadAiKey();
  }

  @override
  void dispose() {
    // Release the forms' field controllers.
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _aiKeyController.dispose();
    super.dispose();
  }

  // Reads the saved AI key into its field (wave
  // 92). No store handed in = no section, no read.
  Future<void> _loadAiKey() async {
    final store = widget.aiKeyStore;
    if (store == null) return;
    final key = await store.load();
    if (!mounted) return;
    _aiKeyController.text = key;
  }

  // Saves the field's key as THE key (wave 92):
  // one key, replaced whole. An emptied field
  // removes the key — back to the phone-only app.
  Future<void> _saveAiKey() async {
    final store = widget.aiKeyStore;
    if (store == null || _aiKeyBusy) return;
    setState(() => _aiKeyBusy = true);
    final value = _aiKeyController.text.trim();
    if (value.isEmpty) {
      await store.clear();
    } else {
      await store.save(value);
    }
    if (!mounted) return;
    setState(() {
      _aiKeyBusy = false;
      _aiKeyNote = value.isEmpty
          ? 'The key was removed. The app picks moments on this phone, as before.'
          : 'Key saved on this phone.';
    });
  }

  // Tests the field's key (wave 92): ONE tiny
  // request through the picker, and the outcome in
  // plain words — works / not accepted / limit
  // reached / unreachable / service error. An
  // unsaved edit is tested as typed (the test
  // answers for the key in the field).
  Future<void> _testAiKey() async {
    final ai = widget.ai;
    if (ai == null || _aiKeyBusy) return;
    final value = _aiKeyController.text.trim();
    if (value.isEmpty) {
      setState(() {
        _aiKeyNote = 'Type or paste a key first, then test it.';
      });
      return;
    }
    setState(() {
      _aiKeyBusy = true;
      _aiKeyNote = 'Testing the key\u2026';
    });
    final check = await ai.testKey(value);
    if (!mounted) return;
    setState(() {
      _aiKeyBusy = false;
      _aiKeyNote = switch (check) {
        AiKeyCheck.works => 'The key works.',
        AiKeyCheck.invalidKey =>
          'That key was not accepted — check it and try again.',
        AiKeyCheck.quotaReached =>
          'The key works, but its free limit is reached for now. It resets daily.',
        AiKeyCheck.unreachable =>
          'Google could not be reached — check the internet connection and try again.',
        AiKeyCheck.serviceError =>
          'The AI service answered with an error — try again later.',
      };
    });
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

  // Reads the saved defaults for the Appearance section.
  Future<void> _loadDefaults() async {
    // Ask the store (fallbacks come back for anything unsaved).
    final defaults = await widget.defaultsStore.load();
    if (!mounted) return;
    setState(() => _defaults = defaults);
  }

  // Reads the installed version for the About section.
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

  // Measures the Storage numbers: the cache folder, and the
  // project library's count and total size.
  Future<void> _loadStorage() async {
    // The cache's real size on disk.
    final cacheBytes = await widget.cacheStore.sizeBytes();
    // The library's facts (an absent library reads as an empty
    // one: no projects, no bytes). Reading the list also runs
    // the one-time migration of any pre-library save, so an
    // upgraded phone's project is counted, not missed.
    final library = widget.projectLibrary;
    final projectCount =
        library == null ? 0 : (await library.list()).length;
    final projectBytes =
        library == null ? 0 : await library.totalSizeBytes();
    if (!mounted) return;
    setState(() {
      _cacheBytes = cacheBytes;
      _projectCount = projectCount;
      _projectBytes = projectBytes;
    });
  }

  // Opens one of the account forms, clearing the last refusal and
  // the password fields (an email typed for one form is worth
  // keeping; the name field is pre-filled for Edit name).
  void _openForm(_AccountForm form) {
    setState(() {
      _form = form;
      _formError = '';
      _accountMessage = '';
      _passwordController.clear();
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _passwordVisible = false;
      // Edit name starts from the name the account already has.
      if (form == _AccountForm.editName && _account != null) {
        _nameController.text = _account!.name;
      }
    });
  }

  // Closes the open form, back to the section's normal view.
  void _closeForm() {
    setState(() {
      _form = _AccountForm.none;
      _formError = '';
    });
  }

  // Submits the open form. Sign-in/sign-up go through their store
  // calls as before; Edit name and Change password call their own.
  // Success closes the form and refreshes the section; a refusal
  // stays on the form, in red, in the store's own words.
  Future<void> _submitForm() async {
    setState(() {
      _formBusy = true;
      _formError = '';
    });
    // The store call matching the open form (null = success).
    final String? error;
    switch (_form) {
      case _AccountForm.create:
        error = await widget.accountStore.signUp(
          _nameController.text,
          _emailController.text,
          _passwordController.text,
        );
      case _AccountForm.signIn:
        error = await widget.accountStore.signIn(
          _emailController.text,
          _passwordController.text,
        );
      case _AccountForm.editName:
        error = await widget.accountStore.updateName(_nameController.text);
      case _AccountForm.changePassword:
        error = await widget.accountStore.changePassword(
          _currentPasswordController.text,
          _newPasswordController.text,
        );
      case _AccountForm.none:
        error = null;
    }
    if (!mounted) return;
    if (error != null) {
      // Refused: stay on the form and show the real reason. (The
      // copy exists because a closure cannot use the null-check
      // promotion of the switch-assigned variable above.)
      final refusal = error;
      setState(() {
        _formBusy = false;
        _formError = refusal;
      });
      return;
    }
    // Done: reload the account (a rename shows at once), close the
    // form, clear the password fields, and — for a password change —
    // say so plainly, since the screen itself barely changes.
    final wasPasswordChange = _form == _AccountForm.changePassword;
    final account = await widget.accountStore.currentUser();
    if (!mounted) return;
    setState(() {
      _formBusy = false;
      _form = _AccountForm.none;
      _account = account;
      _passwordController.clear();
      _currentPasswordController.clear();
      _newPasswordController.clear();
    });
    if (wasPasswordChange) {
      // A small toast confirms the invisible success.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your password was changed')),
      );
    }
  }

  // Signs out and returns the section to its entry buttons.
  Future<void> _signOut() async {
    await widget.accountStore.signOut();
    if (!mounted) return;
    setState(() {
      _account = null;
      _form = _AccountForm.none;
      _formError = '';
      _accountMessage = '';
    });
  }

  // "Download my data": builds the data file from the three stores
  // and offers it through the share sheet. When sharing itself is
  // unavailable (a build or platform without the native route), the
  // file is still written and the user is told, in plain words,
  // that it was saved inside the app — never a raw path.
  Future<void> _downloadMyData() async {
    setState(() => _accountMessage = '');
    try {
      // The exporter over this screen's three stores, writing into
      // a folder inside the app's temp area.
      final exporter = DataExporter(
        accountStore: widget.accountStore,
        defaultsStore: widget.defaultsStore,
        projectLibrary: widget.projectLibrary,
        directory: Directory('${Directory.systemTemp.path}/editor_data'),
      );
      // Write the file first, so it exists whatever happens next.
      final file = await exporter.writeFile();
      try {
        // Offer it through the same share route exports use.
        await _mediaSaver.shareFile(file.path);
        if (!mounted) return;
        setState(() {
          _accountMessage =
              'Your data file is ready — pick where to send it.';
        });
      } on MediaSaveException {
        // The share route does not fit here: the file is saved in
        // the app, and the user hears that in plain words.
        if (!mounted) return;
        setState(() {
          _accountMessage =
              'Your data was saved as a file inside the app. '
              'Sharing is not available here, so the file stays '
              'on this phone for now.';
        });
      }
    } catch (e) {
      // A write failure shows its real reason (rule 3).
      if (!mounted) return;
      setState(() {
        _accountMessage = 'Could not make your data file: $e';
      });
    }
  }

  // Asks, then deletes the signed-in account from this phone: the
  // confirm dialog says exactly what goes (the account) and what
  // stays (projects and finished videos).
  Future<void> _confirmDeleteAccount() async {
    // The dialog's answer (true = delete).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This removes your account from this phone. You will be '
          'signed out. Your projects and your finished videos stay '
          'where they are.',
        ),
        actions: [
          // Keep the account: the safe default, listed first.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          // Delete: in red, because it cannot be undone.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove the record + session, then show the signed-out view.
    await widget.accountStore.deleteCurrentAccount();
    if (!mounted) return;
    setState(() {
      _account = null;
      _form = _AccountForm.none;
      _formError = '';
      _accountMessage = '';
    });
  }

  // Saves a changed standing choice. The tap updates the sections
  // at once; the save runs behind it (there is no Save button to
  // forget — one tap applies, like the editor's own panels). The
  // accent also takes effect LIVE: it calls back into the app
  // root to rebuild the theme.
  void _changeDefaults(EditorDefaults next) {
    // Whether the live-applied choice actually changed.
    final accentChanged = next.accentArgb != _defaults.accentArgb;
    setState(() => _defaults = next);
    unawaited(widget.defaultsStore.save(next));
    // Re-theme the whole app with the new seed colour.
    if (accentChanged) widget.onAccentChanged?.call(next.accentArgb);
  }

  // Asks, then clears the thumbnail cache: the dialog's text is
  // the promise the feature stands on — projects are NOT deleted.
  Future<void> _confirmClearCache() async {
    // The dialog's answer (true = clear).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear cache?'),
        content: const Text(
          'Clearing the cache won\u2019t delete your projects. It '
          'only removes the small preview pictures the app made '
          'for the timeline — they will be made again when needed.',
        ),
        actions: [
          // Keep the cache: the safe default, listed first.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          // Clear it.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear cache'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Empty the folder, then re-measure so the row tells the truth.
    await widget.cacheStore.clear();
    await _loadStorage();
  }

  // What's New's manifest source: the handed-in loader when there
  // is one, otherwise the update service — with every failure read
  // as "no notes" so the screen can show its fallback line.
  Future<UpdateManifest?> _loadManifest() async {
    // A test's (or a future caller's) own loader wins.
    final loader = widget.manifestLoader;
    if (loader != null) return loader();
    try {
      return await _updateService.fetchManifest();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.page),
        children: [
          // ---- 1. Account ----
          _sectionHeader('Account'),
          PanelCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAccountSection(),
                // The honesty note, always under the section:
                // this is a local account, not a cloud one.
                const SizedBox(height: 8),
                Text(
                  'Your account stays on this phone for now.',
                  style: TextStyle(
                    fontSize: 12,
                    // The theme's muted tone (Settings lives in
                    // the light shell since wave 28).
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // ---- 2. Appearance ----
          _sectionHeader('Appearance'),
          PanelCard(child: _buildAppearanceSection()),
          const SizedBox(height: 24),
          // ---- 3. Storage ----
          _sectionHeader('Storage'),
          PanelCard(child: _buildStorageSection()),
          const SizedBox(height: 24),
          // ---- 3b. AI key (wave 92) ----
          // Stands only when the key's store and the
          // picker were handed in (the app shell
          // hands both; a bare Settings screen in a
          // test may not).
          if (widget.aiKeyStore != null && widget.ai != null) ...[
            _sectionHeader('AI key (optional)'),
            PanelCard(child: _buildAiKeySection()),
            const SizedBox(height: 24),
          ],
          // ---- 4. Help & support ----
          _sectionHeader('Help & support'),
          PanelCard(child: _buildHelpSection()),
          const SizedBox(height: 24),
          // ---- 5. About & legal ----
          _sectionHeader('About & legal'),
          PanelCard(child: _buildAboutSection()),
        ],
      ),
    );
  }

  // A section's title, in the shared design label style.
  Widget _sectionHeader(String title) {
    return SectionLabel(title, bottomPadding: 10);
  }

  // The Account section's body, per who is signed in and whether a
  // form is open: loading line / signed-in view / entry buttons /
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
    // Signed in: who, the account actions, and the way out — or
    // the edit-name / change-password form when one is open.
    final account = _account;
    if (account != null) {
      // An account form (edit name / change password) replaces the
      // action list while it is open.
      if (_form == _AccountForm.editName ||
          _form == _AccountForm.changePassword) {
        return _buildAccountForm();
      }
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
          // Edit name: renames the greeting (and the stored name).
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              onPressed: () => _openForm(_AccountForm.editName),
              icon: const Icon(Icons.edit, size: 28),
              label: const Text('Edit name', style: TextStyle(fontSize: 14)),
            ),
          ),
          const SizedBox(height: 12),
          // Change password: asks for the current one first.
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              onPressed: () => _openForm(_AccountForm.changePassword),
              icon: const Icon(Icons.lock, size: 28),
              label: const Text(
                'Change password',
                style: TextStyle(fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Download my data: everything the app holds, as one file.
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              onPressed: _downloadMyData,
              icon: const Icon(Icons.download, size: 28),
              label: const Text(
                'Download my data',
                style: TextStyle(fontSize: 14),
              ),
            ),
          ),
          // The download's outcome line (share offered / saved /
          // the real failure reason), when there is one.
          if (_accountMessage.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_accountMessage, style: const TextStyle(fontSize: 16)),
          ],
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
                style: TextStyle(fontSize: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Delete account: quieter than the rest (it is the one
          // destructive row), red, and always behind its dialog.
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _confirmDeleteAccount,
              icon: const Icon(Icons.delete_outline, size: 22),
              label: const Text(
                'Delete account',
                style: TextStyle(fontSize: 16),
              ),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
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
            label: const Text('Sign in', style: TextStyle(fontSize: 14)),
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
              style: TextStyle(fontSize: 14),
            ),
          ),
        ),
      ],
    );
  }

  // The account forms. Which fields show depends on the form:
  // create has name + email + password; sign-in has email +
  // password; edit name has just the name; change password has the
  // current and the new password. The submit button carries the
  // form's own name.
  Widget _buildAccountForm() {
    // The form's shape flags, named for the fields they govern.
    final creating = _form == _AccountForm.create;
    final signingIn = _form == _AccountForm.signIn;
    final editingName = _form == _AccountForm.editName;
    final changingPassword = _form == _AccountForm.changePassword;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Name — create and edit-name only.
        if (creating || editingName) ...[
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Name'),
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 12),
        ],
        // Email — sign-in and create only.
        if (creating || signingIn) ...[
          TextField(
            controller: _emailController,
            decoration: const InputDecoration(labelText: 'Email'),
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 12),
        ],
        // Password — sign-in and create, obscured, with the eye.
        if (creating || signingIn) ...[
          TextField(
            controller: _passwordController,
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                icon: Icon(
                  _passwordVisible
                      ? Icons.visibility_off
                      : Icons.visibility,
                ),
                tooltip: _passwordVisible ? 'Hide password' : 'Show password',
                onPressed: () =>
                    setState(() => _passwordVisible = !_passwordVisible),
              ),
            ),
            obscureText: !_passwordVisible,
          ),
        ],
        // Change password: the current password first (proof it is
        // really the owner), then the new one.
        if (changingPassword) ...[
          TextField(
            controller: _currentPasswordController,
            decoration: const InputDecoration(
              labelText: 'Current password',
            ),
            obscureText: true,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newPasswordController,
            decoration: const InputDecoration(labelText: 'New password'),
            obscureText: true,
          ),
        ],
        // Where a length rule applies (create, change password),
        // state it before the user can break it — otherwise it is
        // learned from the refusal after submitting.
        if (creating || changingPassword) ...[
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
                      : signingIn
                          ? 'Sign in'
                          : editingName
                              ? 'Save name'
                              : 'Change password',
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ),
        // Back — returns to the section's normal view.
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

  // The Appearance section: the accent colour as a row of swatches.
  // The whole theme grows from this one seed colour, so the pick
  // re-themes the app the moment it lands (see _changeDefaults).
  Widget _buildAppearanceSection() {
    // The accent currently in force, matched back to its option so
    // the current name can be shown (an unknown value — e.g. saved
    // by a newer version — names itself plainly).
    final current = accentOptions.firstWhere(
      (o) => o.argb == _defaults.accentArgb,
      orElse: () => const AccentOption('Custom', 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // What the choice does, and which colour is current.
        Text(
          'Accent colour: ${current.name}',
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 4),
        const Text(
          'Buttons and highlights use this colour everywhere.',
          style: TextStyle(fontSize: 14, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        // The swatches: one tappable circle per colour, the
        // current one wearing a check. Wrap keeps the row safe on
        // narrow screens.
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final option in accentOptions)
              _accentSwatch(option, selected: option.argb == _defaults.accentArgb),
          ],
        ),
      ],
    );
  }

  // One accent swatch: a filled circle in the option's colour,
  // ringed when it is the current pick, with a check on top.
  Widget _accentSwatch(AccentOption option, {required bool selected}) {
    return Tooltip(
      message: option.name,
      child: InkWell(
        // Stable key ('accent-swatch-<colour name>') so tests — and
        // any future code — can find one swatch by its colour name.
        key: ValueKey<String>('accent-swatch-${option.name}'),
        customBorder: const CircleBorder(),
        onTap: () =>
            _changeDefaults(_defaults.copyWith(accentArgb: option.argb)),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color(option.argb),
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.onSurface
                  : Colors.transparent,
              width: 3,
            ),
          ),
          // The current pick carries a dark check (readable on
          // every offered colour).
          child: selected
              ? const Icon(Icons.check, color: Colors.black, size: 28)
              : null,
        ),
      ),
    );
  }

  // The Storage section: the cache row (with its real size and
  // the clear flow) and the saved-projects row (the library's
  // count and total size, reported truthfully).
  // The AI key section (wave 92): what the key
  // unlocks, how to get a free one, the ONE field
  // it lives in, Save + Test, and the privacy
  // lines — verbatim-true: the key never leaves
  // the phone except to Google's own API, and only
  // transcript words are ever sent, never a video.
  Widget _buildAiKeySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'With your own Google AI key, PlayCut can '
          'pick moments by MEANING — the best stories, '
          'punchlines and answers in a podcast — and '
          'search topics by what they are about, not '
          'just by the exact words.',
          style: TextStyle(fontSize: 14),
        ),
        const SizedBox(height: 8),
        const Text(
          'The key is free and needs no bank card. '
          'To get one: open aistudio.google.com in a '
          'browser, sign in with a Google account, '
          'choose "Get API key", create a key, then '
          'copy it and paste it here.',
          style: TextStyle(fontSize: 14),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('settings-ai-key-field'),
          controller: _aiKeyController,
          obscureText: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Your Google AI key',
            hintText: 'Paste the key here',
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            FilledButton(
              key: const ValueKey<String>('settings-ai-key-save'),
              onPressed: _aiKeyBusy ? null : _saveAiKey,
              child: const Text('Save key'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey<String>('settings-ai-key-test'),
              onPressed: _aiKeyBusy ? null : _testAiKey,
              child: const Text('Test key'),
            ),
          ],
        ),
        if (_aiKeyNote.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _aiKeyNote,
            key: const ValueKey<String>('settings-ai-key-note'),
            style: const TextStyle(fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        // The privacy lines, plainly: where the key
        // lives, what is sent, and Google's free-tier
        // data term — all true as written, all part
        // of the offer.
        const Text(
          'Your key stays on this phone. When AI is '
          'on, the video\u2019s words (its transcript) '
          'are sent to Google — videos themselves are '
          'never sent.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 4),
        const Text(
          'On Google\u2019s free tier, Google may use '
          'sent text to improve its products.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildStorageSection() {
    // The cache size as the row shows it ("…" while measuring).
    final cacheLabel =
        _cacheBytes == null ? '…' : formatBytes(_cacheBytes!);
    // The saved projects' total size, same treatment.
    final projectLabel =
        _projectBytes == null ? '…' : formatBytes(_projectBytes!);
    // The saved-projects line under the row's title: while the
    // count is still loading it says what the row is about; an
    // empty library says so plainly; otherwise it gives the
    // count and points at the Library tab, where projects are
    // renamed, copied and deleted one by one. There is no delete
    // on THIS row on purpose — one tap here must never be able
    // to wipe the whole library.
    final String projectsLine;
    if (_projectCount == null) {
      projectsLine = 'Your video projects, kept on this phone';
    } else if (_projectCount == 0) {
      projectsLine = 'No projects saved yet';
    } else if (_projectCount == 1) {
      projectsLine =
          '1 project — rename, copy or delete it from the Library tab';
    } else {
      projectsLine = '$_projectCount projects — rename, copy or '
          'delete them from the Library tab';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Clear cache: the size sits on the row itself (CapCut's
        // pattern); tapping opens the confirm dialog whose text
        // promises projects are safe.
        SettingsRow(
          icon: Icons.cached,
          title: 'Clear cache',
          subtitle: 'Preview pictures the app made for the timeline',
          trailing: Text(
            cacheLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          onTap: _confirmClearCache,
        ),
        // Saved projects: a plain information row — the library's
        // count in the line, its total size on the right. No tap,
        // no delete: project management lives on the Library tab.
        SettingsRow(
          icon: Icons.save,
          title: 'Saved projects',
          subtitle: projectsLine,
          trailing: Text(
            projectLabel,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  // The Help & support section: the guide, the FAQ, What's New,
  // and the where-do-videos-go answer as a plain information row.
  Widget _buildHelpSection() {
    return Column(
      children: [
        // Beginner's Guide — the six-step first-video walkthrough.
        SettingsRow(
          icon: Icons.school,
          title: "Beginner's Guide",
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const BeginnersGuideScreen()),
          ),
        ),
        // FAQ & troubleshooting — real answers about this app.
        SettingsRow(
          icon: Icons.help_outline,
          title: 'FAQ & troubleshooting',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const FaqScreen()),
          ),
        ),
        // What's New — the newest release's notes, from the same
        // manifest the updater reads.
        SettingsRow(
          icon: Icons.new_releases,
          title: "What's New",
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => WhatsNewScreen(
                versionLabel: _versionLabel.isEmpty ? '…' : _versionLabel,
                loadManifest: _loadManifest,
              ),
            ),
          ),
        ),
        // Where do my videos go? — a plain information row: the
        // answer is on the row itself, no tap needed.
        const SettingsRow(
          icon: Icons.movie,
          title: 'Where do my videos go?',
          subtitle: 'Finished videos are saved to your Gallery, in the '
              'album Movies/Editor.',
        ),
      ],
    );
  }

  // The About & legal section: the version line, the app's ONE
  // Updates entry, Terms and Policies, and Our promise.
  Widget _buildAboutSection() {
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
        // Updates — the app's single Updates entry (the editor
        // header carries none; this is its one home).
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const UpdatesScreen()),
            ),
            icon: const Icon(Icons.system_update, size: 28),
            label: const Text('Updates', style: TextStyle(fontSize: 14)),
          ),
        ),
        const SizedBox(height: 12),
        // Terms and Policies — Terms, Privacy, and the third-party
        // notices behind one row.
        SettingsRow(
          icon: Icons.policy,
          title: 'Terms and Policies',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LegalScreen(
                versionLabel: _versionLabel.isEmpty ? '…' : _versionLabel,
              ),
            ),
          ),
        ),
        // Our promise — the six promises the app prints and
        // keeps (no watermark, your files are yours, no account
        // in front of the tools, no training on your work,
        // services-not-tools if it ever charges, rules change
        // forwards only), one row beside Terms and Policies.
        SettingsRow(
          icon: Icons.handshake,
          title: 'Our promise',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PromiseScreen()),
          ),
        ),
        // My Brand — the user's own brand kit (colours, logo,
        // title style), one row beside Our promise. Shown only
        // when a kit store was wired into this screen (see the
        // field's note): both of the app's Settings doors pass
        // one.
        if (widget.brandStore != null)
          SettingsRow(
            // A key so tests can address the row directly.
            key: const ValueKey<String>('settings-my-brand'),
            icon: Icons.branding_watermark_outlined,
            title: 'My Brand',
            subtitle: 'Your colours, your logo, your title style',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => BrandScreen(
                  brandStore: widget.brandStore!,
                  logoStore: widget.logoStore,
                  mySoundsStore: widget.mySoundsStore,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
