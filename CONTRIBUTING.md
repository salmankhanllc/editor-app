# Contributing to PlayCut

Welcome — and thank you. PlayCut is built for creators, and the best features
in it started as somebody's request. Whether you write code or not, there is a
way to help.

## Ways to contribute

- **Report a bug.** Open an issue with your phone model, Android version, the
  PlayCut version (Settings shows it), and the steps that led to the problem.
  A short screen recording helps more than anything.
- **Suggest a feature.** Open an issue and describe the clip you were trying
  to make and what got in your way. Real workflows beat wish lists.
- **Add a clip style.** Styles are data, not hard-coded screens — they live in
  `lib/models/clip_style.dart`. Copy an existing style, change its colours,
  title treatment, captions and grade, and send a pull request with a sample
  frame so reviewers can see the look.
- **Add a caption language.** Speech listening and caption languages live
  under `lib/` (see `lib/models/captions.dart`). New languages are welcome.
- **Translate or improve wording.** The app speaks plain language on purpose;
  clearer wording is a real contribution.
- **Fix code.** Pick any open issue, or improve tests — the suite in `test/`
  is large and every fix should keep it green.

## Development setup

1. Install the [Flutter SDK](https://docs.flutter.dev/get-started/install)
   (the project uses Dart `^3.14`).
2. Clone and fetch dependencies:

   ```bash
   git clone https://github.com/salmankhanllc/editor-app.git
   cd editor-app
   flutter pub get
   ```

3. Run the app and the tests:

   ```bash
   flutter run
   flutter test
   ```

## Pull requests

- Keep each pull request to one change, with a short description of what a
  user will notice.
- Run `flutter test` before sending; all tests must pass.
- If your change is visible, include a screenshot or a sample clip frame.
- By contributing, you agree your contribution is licensed under the
  project's [AGPL-3.0 license](LICENSE).

## Ground rules

PlayCut's promise to its users: **videos stay on the device, no accounts, no
tracking.** Contributions must keep that promise — no analytics, no uploads,
no features that quietly send user media anywhere.

Questions? Open an issue, or reach the maintainer on WhatsApp
(+92 330 5913259) for setup and custom-build requests.
