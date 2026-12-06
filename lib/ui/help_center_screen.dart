// help_center_screen.dart — the Help & support content screens:
// a Beginner's Guide and an FAQ, behind one Help Center doorway.
//
// Every word here describes THIS app as it actually behaves since
// wave 85 (the clipper-only app): the guide follows the real flow
// (PlayCut tab → Make Clips → pick a style → clips in the
// Gallery), and every FAQ answer is a true fact about the app
// (clips land in the Gallery's Movies/Editor album; accounts live
// on the phone; Clear cache deletes only preview pictures). If a
// feature changes, this text must change with it — help that
// describes another app is worse than none.
//
// Reached from Settings → Help & support, which opens the guide
// and the FAQ directly, and from the HelpCenterScreen doorway at
// the bottom of this file.

import 'package:material_ui/material_ui.dart';

// The Beginner's Guide: the whole first-clips journey in four
// short steps, in the order a new user actually meets them.
class BeginnersGuideScreen extends StatelessWidget {
  const BeginnersGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Beginner's Guide")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          // The promise at the top: four steps to finished clips.
          Text(
            'Make your first clips in four steps.',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 16),
          // Step 1: get a video onto the phone.
          _GuideStep(
            number: 1,
            title: 'Get a video',
            body: 'On the PlayCut tab, paste a video link and tap '
                'Get video — or tap Pick a video from this phone '
                'and choose one you already have. The video comes '
                'straight to this phone; nothing of yours is '
                'uploaded.',
          ),
          // Step 2: the moments are found on the phone.
          _GuideStep(
            number: 2,
            title: 'Find the moments',
            body: 'Tap Make Clips. The app listens to the video on '
                'this phone and picks the moments from loudness '
                'and speech — no AI picks them. Each moment\u2019s '
                'title is its own spoken words, and you can edit '
                'any title before making.',
          ),
          // Step 3: the look.
          _GuideStep(
            number: 3,
            title: 'Pick a style',
            body: 'Choose the look for this batch: Classic, '
                'Punch or Clean — or My Brand, which dresses the '
                'clips in your own logo, colours and music from '
                'the My Brand tab.',
          ),
          // Step 4: make them and find them.
          _GuideStep(
            number: 4,
            title: 'Make and save your clips',
            body: 'Tap Make clips and the app builds each one on '
                'this phone. Finished clips are saved in your '
                'Gallery, in the album called Movies/Editor — '
                'ready to share.',
          ),
        ],
      ),
    );
  }
}

// One numbered guide step: a big number, a bold title, and one or
// two plain sentences. Stateless and const-friendly.
class _GuideStep extends StatelessWidget {
  // The step's position in the guide (1-based).
  final int number;

  // The step's short title.
  final String title;

  // The step's one-or-two-sentence explanation.
  final String body;

  const _GuideStep({
    required this.number,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The step number in an accent circle.
          CircleAvatar(
            radius: 16,
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            child: Text(
              '$number',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Title over body, taking the rest of the row's width.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The step's title.
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                // The step's explanation.
                Text(body, style: const TextStyle(fontSize: 16)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// The FAQ: real questions with true, short answers, one expandable
// row each so the screen stays scannable.
class FaqScreen extends StatelessWidget {
  const FaqScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('FAQ & troubleshooting')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: const [
          // Where finished clips end up — the most-asked question.
          _FaqItem(
            question: 'Where do my finished clips go?',
            answer: 'Into your Gallery, in the album called '
                'Movies/Editor. Open your Gallery app and look for '
                'that album.',
          ),
          // The honesty question, answered plainly: the whole
          // flow runs on the phone.
          _FaqItem(
            question: 'Does the app upload my videos anywhere?',
            answer: 'No. A video you fetch comes straight to this '
                'phone, the moments are picked on this phone, and '
                'the clips are made on this phone. Nothing you '
                'make is uploaded.',
          ),
          // Sharing: the clip is a Gallery file; the posting
          // happens inside the other app, never by this one.
          _FaqItem(
            question: 'How do I share a clip?',
            answer: 'Finished clips are saved in your Gallery, in '
                'the Movies/Editor album. Open the app you post '
                'to and pick the clip from your Gallery.',
          ),
          // A video the finder could not read moments from.
          _FaqItem(
            question: 'Why did Make Clips find no moments?',
            answer: 'The moments are picked from loudness and '
                'speech, on this phone. A very quiet video, or one '
                'with no speech in it, can leave the app too '
                'little to pick from — try a video with clear '
                'speech.',
          ),
          // Why making clips can take a while.
          _FaqItem(
            question: 'Why does making clips take some time?',
            answer: 'The app builds your finished clips on the '
                'phone itself. Longer videos take more time than '
                'short ones.',
          ),
          // What Clear cache really deletes.
          _FaqItem(
            question: 'What does Clear cache delete?',
            answer: 'Only the small preview pictures the app '
                'makes while it works. Your sounds, your brand '
                'kit and your finished clips are never deleted — '
                'the previews are simply made again when needed.',
          ),
          // How updates arrive.
          _FaqItem(
            question: 'How do updates work?',
            answer: 'Open Settings, scroll down to About & legal, '
                'and tap Updates. The '
                'app checks whether a newer version is ready, and '
                'if there is one it downloads and installs it for '
                'you — you do not need to look for the file yourself.',
          ),
          // The on-phone account, explained once more where users
          // look for it.
          _FaqItem(
            question: 'Why does my account stay on this phone?',
            answer: 'Accounts in this app are kept only on your '
                'phone — there is no server and nothing is uploaded. '
                'That keeps your account private, but it also means '
                'it does not follow you to another phone yet.',
          ),
          // The watermark question, answered as a flat fact.
          _FaqItem(
            question: 'Does the app put a watermark on my videos?',
            answer: 'No. Your videos are yours — the app never adds '
                'a watermark or an ending of its own.',
          ),
        ],
      ),
    );
  }
}

// One FAQ row: the question as the collapsed title, the answer
// revealed underneath on tap (Material's ExpansionTile).
class _FaqItem extends StatelessWidget {
  // The question, in the user's own likely words.
  final String question;

  // The true, short answer.
  final String answer;

  const _FaqItem({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: Text(question, style: const TextStyle(fontSize: 16)),
      children: [
        // The answer, padded to line up with the question.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(answer, style: const TextStyle(fontSize: 16)),
          ),
        ),
      ],
    );
  }
}

// The Help Center doorway: the two help screens above, offered as
// two plain rows. (Settings opens the guide and the FAQ directly
// from its own Help & support section instead — same content, one
// less hop from there.)
class HelpCenterScreen extends StatelessWidget {
  const HelpCenterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help Center')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // The guide row: the first-clips journey in four steps.
          ListTile(
            leading: const Icon(Icons.school),
            title: const Text("Beginner's Guide"),
            subtitle: const Text('Make your first clips in four steps.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const BeginnersGuideScreen(),
              ),
            ),
          ),
          // The FAQ row: answers to the questions users ask most.
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('FAQ & troubleshooting'),
            subtitle: const Text('Answers to common questions.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const FaqScreen(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
