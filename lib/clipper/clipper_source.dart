// clipper_source.dart — the Clipper door's contract with
// YouTube (wave 63, step 1 of the GTA 6 Clipper port sal
// ordered): given a stream link, fetch the video's facts and
// download ONE playable file of it, so the shell can start a
// project whose first clip is that file. Later waves build
// the rest of the clipper (loudness moment-finding, the
// facecam-top layout, captions) on top of the projects this
// door starts — this file is only the door.
//
// Wave 66 widened the door's promise: a fetch now offers a
// LIST of quality options (1080p and above included), not
// one pre-chosen stream. YouTube serves its tall frames as
// separate picture-only and sound-only streams, so an
// option is either a single file (picture and sound
// together) or a PAIR of parts the download fetches one
// after the other and joins with ffmpeg stream copy — no
// re-encode, so the quality the user picked is the quality
// that lands (see [ClipperQualityOption] and
// [buildClipperQualityOptions]).
//
// The YouTube access sits behind the [ClipperSource]
// interface: the real source (youtube_clipper_source.dart)
// runs NewPipeExtractor behind the platform channel,
// and tests drive a fake (test/fakes.dart), so no test ever
// touches the network. The two pure decisions of the door —
// which video id a pasted link names, and how the offered
// streams become quality options — live here as plain
// functions so they are unit-tested without any source at
// all.
//
// Every failure is a [ClipperException] carrying a
// [ClipperErrorKind] and a plain-words message: the screen
// shows the message exactly as written here, so a failure is
// always named (not a YouTube link / unavailable or private /
// age-restricted / no connection / no playable stream) and
// never silent (LESSONS rule 3).

import 'dart:io';

// Why a Clipper step failed, in the kinds the screen (and the
// user) can tell apart.
enum ClipperErrorKind {
  // The pasted text does not name a YouTube video at all.
  notYouTube,

  // The video cannot be watched: private, deleted, or
  // otherwise unavailable.
  unavailable,

  // The video is age-restricted. This app cannot sign in to
  // YouTube, so it cannot fetch these — said plainly, never
  // worked around.
  ageRestricted,

  // The video is a live stream that has not finished: there
  // is no finished file to download yet.
  liveStream,

  // YouTube could not be reached (no connection, or the
  // answer never arrived).
  network,

  // YouTube offered no single playable file (a stream with
  // picture AND sound together) for this video.
  noPlayableStream,

  // The user cancelled the download.
  cancelled,

  // A pair download fetched both parts, but ffmpeg could
  // not join them into the one file the project needs
  // (wave 66). The message carries ffmpeg's real reason.
  mergeFailed,

  // The phone could not give the download a home (no files
  // folder answer, or the write itself failed).
  storage,
}

// A Clipper failure with its kind and its plain-words
// message. toString() returns just the message, like the
// app's other service exceptions.
class ClipperException implements Exception {
  // Which kind of failure this is.
  final ClipperErrorKind kind;

  // The plain-words reason, shown to the user as written.
  final String message;

  const ClipperException(this.kind, this.message);

  @override
  String toString() => message;
}

// What one offered stream carries (wave 66): picture and
// sound together in one file, picture alone, or sound
// alone. YouTube's tall frames come as picture-alone
// streams, which is why the door now thinks in kinds.
enum ClipperStreamKind {
  // One file holding picture and sound together.
  muxed,

  // A file holding picture only.
  videoOnly,

  // A file holding sound only.
  audioOnly,
}

// One stream YouTube offered for a video, as PLAIN FACTS
// (wave 66): the pairing decision below reads only these,
// so tests drive it with made-up facts and never with the
// package's live objects. [handle] is the one exception —
// opaque: the source that made the candidate keeps
// whatever IT needs to download it (the real source keeps
// the package's stream object); nobody else may look
// inside.
class ClipperStreamCandidate {
  // What this stream carries (see [ClipperStreamKind]).
  final ClipperStreamKind kind;

  // The frame's width in pixels (0 for a sound-only
  // stream, which has no frame).
  final int width;

  // The frame's height in pixels (0 for sound-only).
  final int height;

  // The file's size in bytes (0 when YouTube did not say).
  final int sizeBytes;

  // The container's name, lower case ('mp4', 'webm', ...).
  final String container;

  // The picture codec's name ('avc1…', 'vp09…', 'av01…';
  // '' for a sound-only stream).
  final String videoCodec;

  // The sound codec's name ('mp4a…' for AAC, 'opus';
  // '' for a picture-only stream).
  final String audioCodec;

  // The stream's bitrate in bits per second (0 when
  // unstated): the fuller encode at one size is the
  // better variant, so the pairing reads it.
  final int bitrateBps;

  // For a sound-carrying stream: true when this is the
  // video's own default sound track (or it carries no
  // track marking at all). A pair takes the default track
  // over a dubbed one of the same codec.
  final bool isDefaultAudio;

  // The source's own download handle (see the class note).
  final Object? handle;

  const ClipperStreamCandidate({
    required this.kind,
    required this.width,
    required this.height,
    required this.sizeBytes,
    required this.container,
    this.videoCodec = '',
    this.audioCodec = '',
    this.bitrateBps = 0,
    this.isDefaultAudio = false,
    this.handle,
  });

  // The frame's smaller side in pixels — the number a
  // stream's "720p" style label names, for landscape and
  // portrait alike (0 for sound-only).
  int get shortSide => width < height ? width : height;

  // True when the picture codec is AVC (H.264): the codec
  // an MP4 pair carries, joined with AAC sound by stream
  // copy.
  bool get isAvc => videoCodec.toLowerCase().startsWith('avc1');

  // True when the picture codec is AV1 in an MP4
  // container: also stream-copyable into MP4.
  bool get isAv1 => videoCodec.toLowerCase().startsWith('av01');

  // True when the sound codec is AAC: the sound an MP4
  // file carries.
  bool get isAac => audioCodec.toLowerCase().startsWith('mp4a');

  // True when the sound codec is Opus: the sound a WebM
  // file carries.
  bool get isOpus => audioCodec.toLowerCase().startsWith('opus');

  // True for an MP4 container: the container every player
  // and this app's own engine reads without complaint.
  bool get isMp4Container => container.toLowerCase() == 'mp4';

  // The file extension a download of this stream is saved
  // under: the container's name when it is a plain word,
  // 'mp4' otherwise (a name the engine cannot read as an
  // extension must never reach a file name).
  String get fileExtension {
    // The container, folded to a plain lower-case word.
    final cleaned = container.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
    return cleaned.isEmpty ? 'mp4' : cleaned;
  }
}

// One quality the confirm card offers (wave 66): a frame
// height, the container the FINISHED file will be, the
// total size when it is known, and the part (or pair of
// parts) the download will fetch to make it. An option is
// either single-file (a muxed candidate — picture and
// sound together) or a PAIR (a picture-only candidate plus
// a sound-only candidate, joined by ffmpeg stream copy
// after both land). The card speaks of options; only the
// source's download reads the parts inside.
class ClipperQualityOption {
  // The finished frame's width in pixels.
  final int width;

  // The finished frame's height in pixels.
  final int height;

  // The container the FINISHED file will be ('mp4' or
  // 'webm'), stated honestly: a VP9 pair lands as WebM,
  // never as an MP4 wearing WebM goods.
  final String container;

  // The total size in bytes of everything the download
  // fetches (the pair's parts summed), or 0 when any
  // part's size was not stated — the card then shows no
  // size rather than a wrong one.
  final int sizeBytes;

  // The picture part: the muxed candidate for a
  // single-file option, the picture-only candidate for a
  // pair.
  final ClipperStreamCandidate videoPart;

  // The sound part of a pair (null for a single-file
  // option, whose sound rides inside [videoPart]).
  final ClipperStreamCandidate? audioPart;

  const ClipperQualityOption({
    required this.width,
    required this.height,
    required this.container,
    required this.sizeBytes,
    required this.videoPart,
    this.audioPart,
  });

  // True when this option downloads as two parts that
  // must be joined (see the class note).
  bool get isPair => audioPart != null;

  // The frame's smaller side in pixels — the number the
  // height label names ("1080p"), for landscape and
  // portrait alike.
  int get shortSide => width < height ? width : height;

  // The height in the picker's words: "1080p".
  String get heightLabel => '${shortSide}p';

  // The resolution in the confirm card's words: the exact
  // frame size, e.g. "1920 × 1080".
  String get resolutionLabel => '$width × $height';

  // The file extension the finished file is saved under:
  // the final container's name, cleaned the candidate's
  // way (see [ClipperStreamCandidate.fileExtension]).
  String get fileExtension {
    // The container, folded to a plain lower-case word.
    final cleaned = container.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
    return cleaned.isEmpty ? 'mp4' : cleaned;
  }
}

// What a fetch hands back: everything the confirm card
// shows, plus the quality options the user picks from
// (wave 66 — see [buildClipperQualityOptions]).
class ClipperVideoInfo {
  // The YouTube video id the link named.
  final String videoId;

  // The video's title, as YouTube names it.
  final String title;

  // The channel's name, as YouTube names it.
  final String author;

  // The video's length (zero when YouTube did not say —
  // the card then simply shows no length).
  final Duration duration;

  // How many views YouTube states for the video, or
  // null when it states none (wave 88) — the Fact
  // card's counting fact. A hidden or unstated count
  // is carried as null, never as a guess.
  final int? viewCount;

  // A picture for the video (YouTube's own thumbnail URL).
  final String thumbnailUrl;

  // The quality options, tallest first (never empty: a
  // fetch that can build none fails with
  // [ClipperErrorKind.noPlayableStream] instead). The
  // first is the card's standing selection until the user
  // picks another.
  final List<ClipperQualityOption> options;

  const ClipperVideoInfo({
    required this.videoId,
    required this.title,
    required this.author,
    required this.duration,
    this.viewCount,
    required this.thumbnailUrl,
    required this.options,
  });

  // The option the card selects before the user picks:
  // the tallest (the list stands tallest-first).
  ClipperQualityOption get defaultOption => options.first;
}

// One video in a channel's recent list (wave 86): the
// plain facts the channel screen's rows show and the
// download queue works from. Everything here is the
// extractor's own statement — a fact it could not
// state is carried as its unknown shape (a zero
// length for a live item, a null view count), never
// as a guess.
class ClipperChannelVideo {
  // The YouTube video id the item names (derived from
  // its watch URL by the one parser — see
  // extractYouTubeVideoId).
  final String videoId;

  // The video's title, as YouTube names it.
  final String title;

  // The video's length (zero for a live or upcoming
  // item, whose length does not exist yet).
  final Duration duration;

  // How many views YouTube states, or null when it
  // states none — the row then shows no count rather
  // than a wrong one.
  final int? viewCount;

  // A picture for the video (YouTube's own thumbnail
  // URL; '' when the extractor offered none — the row
  // then shows its placeholder).
  final String thumbnailUrl;

  // True when the item is broadcasting (or scheduled)
  // rather than a finished video: it cannot be
  // downloaded, and the channel screen says so on its
  // row instead of offering it for the queue.
  final bool isLive;

  const ClipperChannelVideo({
    required this.videoId,
    required this.title,
    required this.duration,
    required this.viewCount,
    required this.thumbnailUrl,
    required this.isLive,
  });
}

// What a channel fetch hands back (wave 86): the
// channel's own facts for the channel screen's header,
// plus its recent videos, newest first as the
// extractor listed them.
class ClipperChannelInfo {
  // The channel's name, as YouTube names it.
  final String name;

  // The channel's picture (its avatar URL; '' when
  // the extractor offered none — the header then
  // shows the name's initial instead).
  final String avatarUrl;

  // How many subscribers YouTube states, or null
  // when it states none (a hidden count is a fact,
  // shown as no count rather than a wrong one).
  final int? subscriberCount;

  // The recent videos, in the extractor's own order
  // (newest first on a channel's videos tab). May be
  // empty — a channel whose videos could not be
  // listed — which the screen says plainly.
  final List<ClipperChannelVideo> videos;

  const ClipperChannelInfo({
    required this.name,
    required this.avatarUrl,
    required this.subscriberCount,
    required this.videos,
  });
}

// Which phase a running download stands in (wave 66): a
// single-file option only ever downloads; a pair downloads
// its two parts and then merges them — and the card says
// "Merging…" for that phase, so a long join never poses as
// a stalled download.
enum ClipperDownloadStage {
  // Bytes are arriving (the one part, or a pair's parts).
  downloading,

  // Both parts of a pair are in: ffmpeg is joining them.
  merging,
}

// One running download: the screen watches [progress] and
// [stage], awaits [result], and calls [cancel] from its
// Cancel button. A cancelled download deletes its partial
// files and completes [result] with a [ClipperException]
// of kind [ClipperErrorKind.cancelled] — a cancel is an
// outcome the caller handles, never a hang.
abstract class ClipperDownload {
  // Download progress as a fraction (0.0–1.0) whenever the
  // total size is known; a null event means "still working,
  // size unknown". The stream closes when the download ends
  // (in success or failure).
  Stream<double?> get progress;

  // The phase the download stands in (see
  // [ClipperDownloadStage]): starts at downloading; a pair
  // moves to merging once both parts are in. The stream
  // closes when the download ends.
  Stream<ClipperDownloadStage> get stage;

  // The finished file (in the app's own files folder), or
  // the [ClipperException] that ended the download.
  Future<File> get result;

  // Asks the download to stop. Safe to call more than once,
  // and after the download has already ended.
  Future<void> cancel();
}

// What every Clipper source must be able to do.
abstract class ClipperSource {
  // Looks the video up and builds its quality options:
  // the facts the confirm card shows. Throws a
  // [ClipperException] naming the failure (unavailable,
  // age-restricted, live, network, no playable stream).
  Future<ClipperVideoInfo> fetchInfo(String videoId);

  // Looks the CHANNEL [channelUrl] names up (wave 86):
  // its facts and its recent videos, for the channel
  // screen. The URL is the canonical one
  // [extractYouTubeChannelUrl] built — the extractor
  // is addressed by URL, like the video path. Throws
  // a [ClipperException] naming the failure, the same
  // voice as [fetchInfo].
  Future<ClipperChannelInfo> fetchChannel(String channelUrl);

  // Starts downloading the quality [option] of [info] the
  // user picked. The download runs in the background of
  // the returned task; its file lands in the app's own
  // files folder (never a temp folder — the file becomes
  // a project's source, and a project's sources must not
  // be cleared from under it).
  ClipperDownload startDownload(
    ClipperVideoInfo info,
    ClipperQualityOption option,
  );
}

// The hosts whose links this door accepts: YouTube's own
// (with its common subdomains) and the short youtu.be host.
// Anything else is not a YouTube link for this door.
const Set<String> _youTubeHosts = {
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
  'youtu.be',
};

// A YouTube video id is exactly 11 characters of letters,
// digits, dash and underscore.
final RegExp _videoIdShape = RegExp(r'^[A-Za-z0-9_-]{11}$');

// The video id a pasted [input] names, or null when the
// input is not a YouTube video link this door accepts.
// Accepted shapes:
//   youtube.com/watch?v=ID (any other query parts allowed)
//   youtu.be/ID
//   youtube.com/shorts/ID, /live/ID, /embed/ID, /v/ID
// Surrounding spaces and a missing scheme are forgiven (a
// pasted link often arrives as "youtu.be/…" with no
// "https://"); a bare id with no link around it is NOT
// accepted — the door takes links, and guessing at bare
// text would fetch videos the user never linked to.
String? extractYouTubeVideoId(String input) {
  // The pasted text, tidied: spaces around a paste are not
  // part of the link.
  var text = input.trim();
  if (text.isEmpty) return null;
  // A schemeless paste gets the scheme the parser needs.
  if (!text.contains('://')) text = 'https://$text';
  // Parse it as a URL; text that is not a URL names nothing.
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  // The host must be one of YouTube's own (folded lower —
  // hosts are case-insensitive, pastes are not always tidy).
  final host = uri.host.toLowerCase();
  if (!_youTubeHosts.contains(host)) return null;
  // The path's segments, without the empty ones a leading
  // or trailing slash leaves.
  final segments = [
    for (final segment in uri.pathSegments)
      if (segment.isNotEmpty) segment,
  ];
  // youtu.be/ID: the id is the one and only segment.
  if (host == 'youtu.be') {
    if (segments.length != 1) return null;
    return _videoIdShape.hasMatch(segments.single)
        ? segments.single
        : null;
  }
  // youtube.com/watch?v=ID: the id rides in the query.
  if (segments.length == 1 && segments.single == 'watch') {
    // The v parameter (null when the link carries none).
    final id = uri.queryParameters['v'];
    if (id == null) return null;
    return _videoIdShape.hasMatch(id) ? id : null;
  }
  // youtube.com/shorts/ID, /live/ID, /embed/ID, /v/ID: the
  // id is the segment after the kind word.
  if (segments.length == 2 &&
      const {'shorts', 'live', 'embed', 'v'}.contains(segments.first)) {
    return _videoIdShape.hasMatch(segments[1]) ? segments[1] : null;
  }
  // Every other YouTube page (a channel, a playlist, the
  // home page) names no single video.
  return null;
}

// A channel handle's shape: '@' then letters, digits,
// dots, dashes and underscores (YouTube's own handle
// alphabet).
final RegExp _handleShape = RegExp(r'^@[A-Za-z0-9._-]+$');

// A channel id's shape: 'UC' then 22 characters of the
// video-id alphabet (24 in all).
final RegExp _channelIdShape = RegExp(r'^UC[A-Za-z0-9_-]{22}$');

// A legacy channel name's shape (/c/<name>, /user/<name>):
// letters, digits, dots, dashes and underscores.
final RegExp _legacyNameShape = RegExp(r'^[A-Za-z0-9._-]+$');

// The canonical channel URL a pasted [input] names
// (wave 86), or null when the input is not a YouTube
// CHANNEL link. Accepted shapes (the tab sub-pages a
// copied channel link often carries — /@name/videos,
// /channel/UC…/shorts — name the same channel, so the
// answer is the channel's own root URL):
//   youtube.com/@handle
//   youtube.com/channel/UC…
//   youtube.com/c/<name>
//   youtube.com/user/<name>
// Surrounding spaces and a missing scheme are forgiven,
// exactly as the video parser forgives them. youtu.be
// names videos only, never a channel; a watch / shorts
// link names a video, never a channel (the video parser
// claims those first — see classifyYouTubeLink).
String? extractYouTubeChannelUrl(String input) {
  // The pasted text, tidied like the video parser's.
  var text = input.trim();
  if (text.isEmpty) return null;
  // A schemeless paste gets the scheme the parser needs.
  if (!text.contains('://')) text = 'https://$text';
  // Parse it as a URL; text that is not a URL names
  // nothing.
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  // The host must be one of YouTube's own — and not
  // youtu.be, which serves video ids only.
  final host = uri.host.toLowerCase();
  if (!_youTubeHosts.contains(host) || host == 'youtu.be') {
    return null;
  }
  // The path's segments, without the empty ones.
  final segments = [
    for (final segment in uri.pathSegments)
      if (segment.isNotEmpty) segment,
  ];
  if (segments.isEmpty) return null;
  // The channel's root, in the link's own form: the
  // answer is always the canonical root URL, so the
  // extractor is asked for the channel itself, never
  // for one of its tab pages.
  final first = segments.first;
  // youtube.com/@handle — the handle IS the first
  // segment (further segments name its tabs).
  if (first.startsWith('@')) {
    if (!_handleShape.hasMatch(first)) return null;
    return 'https://www.youtube.com/$first';
  }
  // The two-segment forms: the kind word, then the
  // channel's own name or id.
  if (segments.length >= 2) {
    final second = segments[1];
    switch (first) {
      case 'channel':
        if (!_channelIdShape.hasMatch(second)) return null;
        return 'https://www.youtube.com/channel/$second';
      case 'c':
        if (!_legacyNameShape.hasMatch(second)) return null;
        return 'https://www.youtube.com/c/$second';
      case 'user':
        if (!_legacyNameShape.hasMatch(second)) return null;
        return 'https://www.youtube.com/user/$second';
    }
  }
  // Every other YouTube page (a video, a playlist, the
  // home page) names no channel.
  return null;
}

// What a pasted link names (wave 86): the door's one
// routing answer, so the screen never has to guess
// which parser to believe.
enum ClipperLinkKind {
  // A single video (the standing door).
  video,

  // A channel (the channel screen and its queue).
  channel,

  // Neither — refused in plain words.
  neither,
}

// Classifies a pasted [input]: a video link first (a
// watch link on a channel's page still names its
// video), then a channel link, then neither.
ClipperLinkKind classifyYouTubeLink(String input) {
  if (extractYouTubeVideoId(input) != null) {
    return ClipperLinkKind.video;
  }
  if (extractYouTubeChannelUrl(input) != null) {
    return ClipperLinkKind.channel;
  }
  return ClipperLinkKind.neither;
}

// Builds the confirm card's quality options from the
// streams YouTube offered, as plain candidate facts (wave
// 66). The rules:
//   1. A muxed candidate becomes a single-file option in
//      its own container.
//   2. A picture-only candidate in an MP4 container (AVC
//      or AV1 picture) pairs with the best AAC sound-only
//      candidate; the finished file is MP4 — the pair
//      joins by stream copy, no re-encode.
//   3. A picture-only candidate in a WebM container (VP9
//      or AV1 picture — YouTube's 1440p/2160p shape) pairs
//      with the best Opus sound-only candidate; the
//      finished file is WebM, and the option SAYS WebM:
//      WebM goods are never dressed as MP4.
//   4. A picture-only candidate with no sound it can
//      honestly join (a WebM picture when only AAC sound
//      exists, say) makes no option — a silent file is
//      never offered as a quality.
//   5. ONE option per height: when several variants stand
//      at one height (an MP4 pair and a muxed file at
//      720p, say), the best stands — an MP4 pair first,
//      then an MP4 single file, then a WebM pair, then a
//      WebM single file; at one rank the fuller encode
//      (the higher picture bitrate, then the bigger total)
//      wins.
//   6. The list stands tallest-first, so the first option
//      is the card's standing selection. No candidates (or
//      none that pair) answers an empty list, which the
//      caller reports as "no playable stream".
// Height here is the frame's SHORT side, so a portrait
// stream is judged by the same number its "720p" label
// would carry.
List<ClipperQualityOption> buildClipperQualityOptions(
  List<ClipperStreamCandidate> candidates,
) {
  // The sound pools the pairs draw from: AAC for MP4
  // pairs, Opus for WebM pairs (the best of each, by
  // [_bestAudio]).
  final aac = _bestAudio(candidates, (c) => c.isAac);
  final opus = _bestAudio(candidates, (c) => c.isOpus);

  // Every variant on offer, before the one-per-height
  // thinning: muxed singles and joinable pairs.
  final variants = <ClipperQualityOption>[];
  for (final candidate in candidates) {
    switch (candidate.kind) {
      case ClipperStreamKind.muxed:
        // A single file: the option is the candidate
        // itself, in its own container, at its own size.
        variants.add(ClipperQualityOption(
          width: candidate.width,
          height: candidate.height,
          container: candidate.container,
          sizeBytes: candidate.sizeBytes,
          videoPart: candidate,
        ));
      case ClipperStreamKind.videoOnly:
        // A pair, when a sound exists that this picture
        // can honestly join by stream copy: MP4 pictures
        // take AAC into MP4; WebM pictures take Opus into
        // WebM. Any other shape makes no option (rule 4).
        // The sound this picture pairs with (null = none).
        final ClipperStreamCandidate? sound =
            candidate.isMp4Container ? aac : opus;
        if (sound != null) {
          variants.add(ClipperQualityOption(
            width: candidate.width,
            height: candidate.height,
            // The finished file's container follows the
            // picture's family (MP4 picture → MP4 file,
            // WebM picture → WebM file).
            container: candidate.isMp4Container ? 'mp4' : 'webm',
            // The total is the parts summed; a part whose
            // size was never stated makes the total
            // unknown (0), never a half-known guess.
            sizeBytes: candidate.sizeBytes > 0 && sound.sizeBytes > 0
                ? candidate.sizeBytes + sound.sizeBytes
                : 0,
            videoPart: candidate,
            audioPart: sound,
          ));
        }
      case ClipperStreamKind.audioOnly:
        // Sound alone is never an option by itself: it
        // only rides inside a pair (built above).
        break;
    }
  }

  // One option per height: group the variants by their
  // short side and keep each group's best (rule 5).
  // The heights, tallest first — the list's final order.
  final heights = <int>{
    for (final variant in variants) variant.shortSide,
  }.toList()
    ..sort((a, b) => b.compareTo(a));
  return [
    for (final height in heights)
      // This height's variants, best first; the best one
      // stands as the height's option.
      (variants.where((v) => v.shortSide == height).toList()
            ..sort(_bestVariantFirst))
          .first,
  ];
}

// The best sound-only candidate a pair may take, among
// those [matches] accepts (AAC for MP4 pairs, Opus for
// WebM pairs): the video's own default track first (a
// dubbed track never displaces it), then the fuller
// encode (the higher bitrate, then the bigger file).
// Null when no sound-only candidate matches at all.
ClipperStreamCandidate? _bestAudio(
  List<ClipperStreamCandidate> candidates,
  bool Function(ClipperStreamCandidate) matches,
) {
  // The matching sound-only pool.
  final pool = [
    for (final candidate in candidates)
      if (candidate.kind == ClipperStreamKind.audioOnly &&
          matches(candidate))
        candidate,
  ];
  if (pool.isEmpty) return null;
  pool.sort((a, b) {
    // The default track beats a non-default one.
    if (a.isDefaultAudio != b.isDefaultAudio) {
      return a.isDefaultAudio ? -1 : 1;
    }
    // Then the fuller encode: bitrate, then size.
    final byBitrate = b.bitrateBps.compareTo(a.bitrateBps);
    if (byBitrate != 0) return byBitrate;
    return b.sizeBytes.compareTo(a.sizeBytes);
  });
  return pool.first;
}

// A quality variant's rank for the one-per-height choice
// (rule 5): an MP4 pair stands first, then an MP4 single
// file, then a WebM pair, then a WebM single file; any
// other container's single file stands last. Lower is
// better.
int _variantRank(ClipperQualityOption option) {
  // The finished container, folded for matching.
  final container = option.container.toLowerCase();
  if (container == 'mp4') return option.isPair ? 0 : 1;
  if (container == 'webm') return option.isPair ? 2 : 3;
  return 4;
}

// Orders two variants at ONE height, best first: the
// rank (see [_variantRank]), then the fuller encode —
// the picture's higher bitrate, then the bigger total.
int _bestVariantFirst(ClipperQualityOption a, ClipperQualityOption b) {
  // The rank decides first.
  final byRank = _variantRank(a).compareTo(_variantRank(b));
  if (byRank != 0) return byRank;
  // Then the picture's fuller encode.
  final byBitrate =
      b.videoPart.bitrateBps.compareTo(a.videoPart.bitrateBps);
  if (byBitrate != 0) return byBitrate;
  // Then the bigger total file.
  return b.sizeBytes.compareTo(a.sizeBytes);
}
