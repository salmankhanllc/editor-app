// legal_screen.dart — "Terms and Policies" (Settings → About &
// legal): the app's Terms of Service, its Privacy Policy, and the
// third-party software notices. This file also holds the "Our
// promise" page, which Settings' About section links beside
// Terms and Policies.
//
// The texts are short and written FOR THIS APP — they describe
// what the app really does (everything is made on the phone; the
// only network calls are the video fetches you ask for and the
// update check; no analytics, no ads, no tracking), not
// boilerplate copied from a platform's policy. If the app's
// behaviour ever changes, these texts must change with it. The
// notices row opens Flutter's own LicensePage, which lists the
// real bundled licences (Flutter, the FFmpeg kit, and every
// package) from the app itself — nothing typed by hand, so it can
// never drift from what actually shipped.

import 'package:material_ui/material_ui.dart';

// The Terms and Policies list: three rows, each opening its page.
class LegalScreen extends StatelessWidget {
  // The installed version's label, shown on the notices page so
  // the licences are tied to the build the user is running.
  final String versionLabel;

  const LegalScreen({super.key, required this.versionLabel});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Terms and Policies')),
      body: ListView(
        children: [
          // Terms of Service — the short plain terms of use.
          ListTile(
            leading: const Icon(Icons.description),
            title: const Text(
              'Terms of Service',
              style: TextStyle(fontSize: 17),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TermsScreen()),
            ),
          ),
          // Privacy Policy — what stays on the phone, and the one
          // network call, stated plainly.
          ListTile(
            leading: const Icon(Icons.privacy_tip),
            title: const Text(
              'Privacy Policy',
              style: TextStyle(fontSize: 17),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PrivacyScreen()),
            ),
          ),
          // Third-party notices — Flutter's built-in licence page,
          // fed by the licences actually bundled in this build.
          ListTile(
            leading: const Icon(Icons.article),
            title: const Text(
              'Third-party software notices',
              style: TextStyle(fontSize: 17),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Cutroom',
              applicationVersion: versionLabel,
            ),
          ),
        ],
      ),
    );
  }
}

// The Terms of Service page: short, plain, and true for this app.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _LegalTextScreen(
      title: 'Terms of Service',
      paragraphs: [
        'Cutroom is a video clipping app that runs on your '
            'phone: it fetches a video, finds its moments and '
            'makes short clips from them. By using it, you agree '
            'to these terms.',
        'The app is provided as-is. We work hard to keep it '
            'working well, but we cannot promise it will never '
            'have a fault, and we are not responsible for losses '
            'caused by a fault.',
        'Your videos are yours. You are responsible for the '
            'videos you make with the app, and for having the '
            'right to use the clips and music you put in them.',
        'Everything the app keeps for you — your sounds, your '
            'brand kit, your settings and your account — is '
            'stored on your phone. If you delete the app, that '
            'information is deleted with it.',
        'The app may offer updates from time to time. An update '
            'can add, change or remove features, and these terms '
            'apply to every version.',
        'The app never adds a watermark or an ending of its own '
            'to your videos.',
      ],
    );
  }
}

// The Privacy Policy page: what the app holds, where it lives,
// and the network calls it makes — stated truthfully.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const _LegalTextScreen(
      title: 'Privacy Policy',
      paragraphs: [
        'Cutroom keeps your information on your phone. Your '
            'sounds, your brand kit, your settings and your '
            'account are stored only on this device, and are '
            'never uploaded anywhere.',
        'The app does not collect analytics, does not show ads, '
            'and does not track you.',
        'The app connects to the internet for two things only, '
            'both at your asking: fetching a video when you paste '
            'its link, and checking for updates. The update check '
            'downloads a small file that says what the newest '
            'version is, and sends no personal information — no '
            'name, no email, nothing about your videos.',
        'Your account password is never stored. The app keeps '
            'only a scrambled check of it, on this phone, so it '
            'can recognise your password when you sign in.',
        'Finished clips go where you send them: into your '
            'Gallery when they are made, and to another app only '
            'when you choose to share them.',
        'If you delete the app, everything it stored on the '
            'phone is deleted with it. There is no copy anywhere '
            'else, because there is no server.',
      ],
    );
  }
}

// "Our promise" (Settings → About & legal, beside Terms and
// Policies): the six promises this app makes to the people who
// work with it, printed where anyone can read them — the fence
// clauses from the research pool (FL Studio's lifetime-updates
// witness, ZBrush's broken one, Unreal's grandfathering) written
// as OUR side of the bargain. Each promise is a headline and one
// plain line; the fifth promise is a single sentence in the
// brief, so it stands as a headline with no line under it. If the
// app's behaviour ever changes, this page must change with it —
// a promise the app no longer keeps may not stay printed.
class PromiseScreen extends StatelessWidget {
  const PromiseScreen({super.key});

  // The six promises, in order: each a (headline, line) pair,
  // the line empty when the headline is the whole promise.
  static const List<(String, String)> promises = [
    (
      'No watermark. Ever.',
      'Your videos leave this app clean — nothing '
          'stamped on them, nothing added at the end.',
    ),
    (
      'Your files are yours.',
      'Your clips and videos live on your phone, in a plain '
          'form you can keep. Nothing expires, and nothing is '
          'locked.',
    ),
    (
      'No account stands in front of your tools.',
      'Everything in this app works without signing in — the '
          'tools are never held back behind an account.',
    ),
    (
      'No training on your work.',
      'Your videos are never used to train anything.',
    ),
    (
      'If this app ever charges, it will charge for services — '
          'never for your tools, your saves, or your exports.',
      '',
    ),
    (
      'Rules change forwards only.',
      'If the terms ever change, work you already made keeps '
          'the terms it was made under.',
    ),
  ];

  // The page's closing line: why the app exists at all.
  static const String closingLine =
      'This app was made so people can work easily and earn '
      'honestly. That is the whole business plan.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Our promise')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // One block per promise: the headline in bold, then
          // its one plain line (the fifth promise's headline is
          // its whole sentence, so it stands alone).
          for (final (headline, line) in promises) ...[
            Text(
              headline,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (line.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(line, style: const TextStyle(fontSize: 16)),
            ],
            const SizedBox(height: 20),
          ],
          // The closing line, set apart from the promises.
          const Divider(),
          const SizedBox(height: 12),
          const Text(closingLine, style: TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}

// A plain legal page: an app bar and the paragraphs in a scrolling
// list, in readable type. Shared by the Terms and Privacy pages so
// the two can never drift apart in shape.
class _LegalTextScreen extends StatelessWidget {
  // The page's title (also its app-bar text).
  final String title;

  // The paragraphs, in order.
  final List<String> paragraphs;

  const _LegalTextScreen({required this.title, required this.paragraphs});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // One text block per paragraph, spaced for reading.
          for (final paragraph in paragraphs) ...[
            Text(paragraph, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}
