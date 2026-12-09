<p align="center">
  <img src="docs/icon.png" width="120" alt="PlayCut icon">
</p>

<h1 align="center">PlayCut</h1>

<p align="center">
  <strong>Turn long videos into short vertical clips — free, open source, and fully on your phone.</strong>
</p>

<p align="center">
  <a href="https://github.com/salmankhanllc/editor-app/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/salmankhanllc/editor-app"></a>
  <a href="LICENSE"><img alt="License: AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20Windows-green">
  <img alt="Built with Flutter" src="https://img.shields.io/badge/built%20with-Flutter-02569B">
</p>

Paste a YouTube link — or pick a video already on your phone — and PlayCut finds the
moments worth clipping, frames them vertically, adds captions and a title in your
chosen style, and hands you finished clips ready for Shorts, Reels and TikTok.

**Everything happens on the device.** Your videos are never uploaded anywhere.
Moments are picked locally from loudness and speech, and every clip's title is
built from its own spoken words.

<p align="center">
  <img src="docs/screenshots/home.png" width="250" alt="PlayCut home screen">
  <img src="docs/screenshots/make-clips.png" width="250" alt="PlayCut Make Clips screen">
</p>

## Who it is for

- **Creators** who record long videos, podcasts, streams or lessons and want
  daily short clips without a desktop editor or a subscription.
- **Podcasters** — Duo, Solo and Studio templates set the layout, style and
  captions for two-voice, one-voice and polished shows in one tap.
- **Small channels and pages** that want every clip to carry their own name,
  logo and colours through the built-in Brand Kit.

## Features

- **Automatic moments** — the strongest moments are found on-device from
  loudness and speech; nothing is uploaded, no account is needed.
- **9 clip styles** — Classic, Punch, Clean, Showcase, Impact, Cinema, Mono,
  Royal and Sport, each with its own title treatment, captions and grade.
- **Podcast templates** — Duo, Solo and Studio presets for podcast layouts.
- **Follow-face framing** — when a face stands in the moment, the frame follows
  it (or splits for two faces); full-frame is always one tap away.
- **Word-by-word captions** — in English, Urdu, Hindi, Punjabi, Arabic and
  Spanish, standard or centre position, and exportable as an `.srt` file.
- **Topic Search** — find moments by keyword instead of scrolling a timeline.
- **Optional AI help** — add your own free Gemini key in Settings and PlayCut
  can suggest moments and titles for podcasts. Your key, your control; the app
  works fully without it.
- **Hook teaser & end card** — clips can open with their loudest 2 seconds and
  close with a card carrying *your* channel name and brand logo.
- **Match a Look** — point PlayCut at a favourite video and it measures that
  video's colours and tone into a style you can reuse.
- **Batch Clips** — queue several videos, choose the settings once, and let
  PlayCut make the clips one by one.
- **Fact card, cut-the-pauses, SFX library** — small touches that make clips
  feel finished, all built in.

## Download

Get the latest Android APK from the
[**Releases**](https://github.com/salmankhanllc/editor-app/releases/latest) page
(current release: v1.2.0). Windows builds are produced from the same source.

## Build from source

You need a [Flutter](https://docs.flutter.dev/get-started/install) SDK
(Dart `^3.14`).

```bash
git clone https://github.com/salmankhanllc/editor-app.git
cd editor-app
flutter pub get
flutter run            # Android device/emulator, or -d windows for desktop
flutter test           # run the test suite
```

## Two ways to use PlayCut

1. **Free and open source (this repo).** Download it, build it, change it —
   PlayCut is yours under the AGPL-3.0 license. The free version is the full
   app, not a demo.
2. **Want it done for you?** If you would rather not install or build anything,
   the maker offers ready builds, setup help and custom tools for creators.
   Message on WhatsApp: **+92 330 5913259**
   ([chat directly](https://wa.me/923305913259)).

## Contributing

PlayCut grows the way open source should — people ask for things and build
things. New clip styles are data, caption languages can be added, and bug
reports with a device model and steps are gold. See
[CONTRIBUTING.md](CONTRIBUTING.md) to get started, or just open an issue with
an idea.

## License

PlayCut is free software under the
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

Why AGPL? PlayCut is free for everyone to use, study and improve — and the
AGPL keeps it that way: anyone who offers a changed version of PlayCut to
others, including as a hosted service, must share their changes back. The
code stays a commons; nobody can quietly take it private.

---

Made by **Salman Khan** (Peshawar, Pakistan) — a self-taught builder who makes
apps and tools so other people can work more easily and earn from their work.
More projects: [salmankhanllc.github.io/salman-khan-portfolio](https://salmankhanllc.github.io/salman-khan-portfolio/)
