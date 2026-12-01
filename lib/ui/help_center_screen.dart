// help_center_screen.dart — the Help & support content screens:
// a Beginner's Guide and an FAQ, behind one Help Center doorway.
//
// Every word here describes THIS app as it actually behaves — the
// guide follows the real tool line (Add Video → Trim → Filters →
// Text → Audio → Export), and every FAQ answer is a true fact
// about the app (exports land in the Gallery's Movies/Editor
// album; accounts live on the phone; Clear cache deletes only
// preview pictures). If a feature changes, this text must change
// with it — help that describes another app is worse than none.
//
// Reached from Settings → Help & support (which opens the guide
// and the FAQ directly), and — since the shell wave — from the
// Home tab's Help shortcut and the Me tab's Help Center row, which
// open the HelpCenterScreen doorway at the bottom of this file.

import 'package:material_ui/material_ui.dart';

// The Beginner's Guide: the whole first-video journey in six
// short steps, in the order a new user actually meets the tools.
class BeginnersGuideScreen extends StatelessWidget {
  const BeginnersGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Beginner's Guide")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          // The promise at the top: six steps to a finished video.
          Text(
            'Make your first video in six steps.',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 16),
          // The pointer at the first-video card (wave 46): the
          // short version of this guide, standing on Home.
          _FirstVideoNote(),
          SizedBox(height: 20),
          // Step 1: get footage onto the timeline.
          _GuideStep(
            number: 1,
            title: 'Add a video',
            body: 'Tap Add Video and pick one or more videos from '
                'your phone. They appear on the line at the bottom — '
                'that is your video, in order.',
          ),
          // Step 2: cut each clip down to the good part.
          _GuideStep(
            number: 2,
            title: 'Trim the ends',
            body: 'Tap a video on the line to choose it, then open '
                'Trim and drag the two ends until only the part you '
                'want is left. Split cuts a video into two pieces.',
          ),
          // Step 3: give it a look.
          _GuideStep(
            number: 3,
            title: 'Pick a filter',
            body: 'Open Filters and tap a look to see it on your '
                'video. The sliders under it make the picture '
                'brighter, stronger or softer.',
          ),
          // Step 4: words on the video.
          _GuideStep(
            number: 4,
            title: 'Add a title',
            body: 'Open Text, type your words, and choose where '
                'they sit, how big they are and what colour they '
                'are. They stay over your video for as long as you '
                'choose — the whole video, or just the first few '
                'seconds.',
          ),
          // Step 5: sound.
          _GuideStep(
            number: 5,
            title: 'Add music',
            body: 'Open Audio and pick a song from your phone. '
                'Set how loud it plays, and turn the video\u2019s own '
                'sound off if the song should play alone.',
          ),
          // Step 6: finish and find the video.
          _GuideStep(
            number: 6,
            title: 'Export your video',
            body: 'Tap Export — the app starts building your '
                'video right away. When it finishes, your video is '
                'saved in your Gallery, in the album called '
                'Movies/Editor — ready to share.',
          ),
        ],
      ),
    );
  }
}

// The note that opens the guide (wave 46): it points at the
// Make your first video card on Home — the short, three-step
// version of this guide that a brand-new user meets first —
// and repeats the card's three steps in the card's own words,
// so the card and the guide always agree. It also says what
// is true: the editor itself shows the steps as the user
// goes (the first project's step line).
class _FirstVideoNote extends StatelessWidget {
  const _FirstVideoNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      // A soft accent panel: a pointer, not a seventh step.
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .primary
            .withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The pointer's heading.
          Text(
            'New here? Start on the Home screen',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 4),
          // The card, described in its own three steps.
          Text(
            'The Make your first video card on the Home screen '
            'is this guide in short: 1. Add your clips, '
            '2. Make it look good, 3. Save your video. Tap '
            'Start on the card and your first project opens, '
            'ready for step 1 — and the app shows each step '
            'at the top of the editor as you go.',
            style: TextStyle(fontSize: 16),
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
          // Where finished videos end up — the most-asked question.
          _FaqItem(
            question: 'Where do my finished videos go?',
            answer: 'Into your Gallery, in the album called '
                'Movies/Editor. Open your Gallery app and look for '
                'that album.',
          ),
          // Posting to TikTok: the button hands the video to the
          // TikTok app itself — the post is finished inside TikTok,
          // never by this app.
          _FaqItem(
            question: 'How do I post to TikTok?',
            answer: 'Export your video, tap Post to TikTok, then '
                'finish the post inside TikTok.',
          ),
          // A clip that vanished from a resumed project.
          _FaqItem(
            question: 'Why is one of my videos missing from my project?',
            answer: 'Your project points at the original videos on '
                'your phone. If an original video was deleted or '
                'moved, the app cannot use it any more, so it is '
                'left out when the project opens again.',
          ),
          // Why exports can take a while.
          _FaqItem(
            question: 'Why does exporting take some time?',
            answer: 'The app builds your finished video on the '
                'phone itself. Longer videos and 1080p quality take '
                'more time than short ones and 720p.',
          ),
          // What Clear cache really deletes.
          _FaqItem(
            question: 'What does Clear cache delete?',
            answer: 'Only the small preview pictures the app makes '
                'for the timeline. Your projects and your finished '
                'videos are never deleted — the previews are simply '
                'made again when needed.',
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
// two plain rows. The shell's Home Help shortcut and Me Help
// Center row open THIS screen (Settings opens the guide and the
// FAQ directly from its own Help & support section instead — same
// content, one less hop from there).
class HelpCenterScreen extends StatelessWidget {
  const HelpCenterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help Center')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // The guide row: the first-video journey in six steps.
          ListTile(
            leading: const Icon(Icons.school),
            title: const Text("Beginner's Guide"),
            subtitle: const Text('Make your first video in six steps.'),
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
