// ClipperExtractor.kt — PlayCut's YouTube extraction engine
// (download fix #2, Dec 2026): the native half of the
// "editor/clipper" platform channel (see MainActivity.kt and
// lib/clipper/youtube_clipper_source.dart).
//
// Why this exists: PlayCut used to read YouTube through the
// youtube_explode_dart package, whose android-client stream
// URLs are single-use per range — a real phone download died
// with HTTP 403 about two-thirds in (v2.3.1), and no retry of
// the same URL could heal it. This file runs NewPipeExtractor
// (the engine inside the NewPipe app, kept current against
// YouTube's SABR / proof-of-origin enforcement) on the phone
// itself: Dart hands over a video id, this engine answers
// with the video's facts and a plain list of stream facts
// (itag, URL, kind, container, codecs, size, bitrate), and
// Dart's own ranged downloader still pours the bytes — so
// the download, cancel and merge behaviour Dart already had
// is untouched, only the source of the URLs changed.
//
// Proven before it shipped (2026-12-02, Rio's machine): the
// same extractor version (v0.27.0) pulled the full 1080p
// stream of the exact video that failed on the phone
// (cpsvhi8tFpE, itag 137, 156,736,772 bytes) in ~10 MB ranged
// chunks — every chunk answered 206, not one 403, no
// re-extraction needed — and the merged file verified as
// 1920x1080 H.264 + AAC, 18:51.
//
// The channel contract:
//   method "extract", argument {"videoId": "<11 chars>"}
//   success: {"title", "author", "durationSeconds",
//             "thumbnailUrl", "streams": [ {stream map}, ... ]}
//   method "extractChannel", argument {"url": "<channel URL>"}
//   success: {"name", "avatarUrl", "subscriberCount",
//             "videos": [ {video item map}, ... ]}
//   failure: a PlatformException whose CODE names the
//   failure ("unavailable", "ageRestricted", "liveStream",
//   "paid", "geoBlocked", "captcha", "network",
//   "extractFailed") — Dart turns each code into the door's
//   plain-words message (clipperExceptionFor in
//   youtube_clipper_source.dart), so the user always sees
//   the real reason (LESSONS.md rule 3).

package com.sal.editor

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors
import okhttp3.MediaType
import okhttp3.OkHttpClient
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.AgeRestrictedContentException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ExtractionException
import org.schabi.newpipe.extractor.exceptions.GeographicRestrictionException
import org.schabi.newpipe.extractor.exceptions.PaidContentException
import org.schabi.newpipe.extractor.exceptions.PrivateContentException
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.exceptions.SignInConfirmNotBotException
import org.schabi.newpipe.extractor.exceptions.YoutubeMusicPremiumContentException
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.AudioTrackType
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import org.schabi.newpipe.extractor.stream.StreamType
import org.schabi.newpipe.extractor.stream.VideoStream
import java.util.concurrent.TimeUnit

// The extractor's HTTP hands: NewPipeExtractor speaks to a
// Downloader interface, and this is the OkHttp-backed one —
// a Kotlin port of the reference implementation the NewPipe
// project itself ships (and the one the Dec 2026 proof
// harness carried). Every request the extractor makes
// (pages, player calls) goes through here; the stream BYTES
// never do — Dart downloads those itself.
private class ClipperOkHttpDownloader(
    // The one OkHttp client every extractor request shares.
    private val client: OkHttpClient
) : Downloader() {

    // Runs one extractor request and wraps the answer in the
    // extractor's own Response shape. An HTTP 429 is YouTube
    // demanding a captcha, which the extractor models as its
    // ReCaptchaException — thrown here, exactly like the
    // reference implementation does. (The @Throws declares
    // the Java-side contract the extractor's callers catch
    // against, which Kotlin would otherwise not emit.)
    @Throws(IOException::class, ReCaptchaException::class)
    override fun execute(request: Request): Response {
        // The request's pieces, as the extractor stated them.
        val httpMethod = request.httpMethod()
        val url = request.url()
        val headers = request.headers()
        val dataToSend = request.dataToSend()

        // The request body: the bytes the extractor wants
        // sent, when it wants any sent at all.
        var requestBody: RequestBody? = null
        if (dataToSend != null && dataToSend.isNotEmpty()) {
            requestBody = dataToSend.toRequestBody(null as MediaType?)
        }
        // OkHttp refuses a body-less POST/PUT/PATCH outright;
        // the extractor phrases those calls with no data only
        // when it truly wants an empty body, so give it one
        // rather than crashing the extraction.
        if (requestBody == null &&
            (httpMethod == "POST" || httpMethod == "PUT" || httpMethod == "PATCH")
        ) {
            requestBody = ByteArray(0).toRequestBody(null as MediaType?)
        }

        // The OkHttp request: the extractor's method, URL and
        // every header it set, copied across one by one.
        val requestBuilder = okhttp3.Request.Builder()
            .method(httpMethod, requestBody)
            .url(url)
        for ((name, values) in headers) {
            for (value in values) {
                requestBuilder.addHeader(name, value)
            }
        }

        // Send it, and translate the answer. The response is
        // closed on every way out (the body is read fully
        // here, into the extractor's string-based Response).
        client.newCall(requestBuilder.build()).execute().use { response ->
            // 429: YouTube's captcha demand (see the header).
            if (response.code == 429) {
                throw ReCaptchaException("reCaptcha challenge requested", url)
            }
            // The answer's body as text (pages and player
            // JSON are all the extractor ever asks for).
            val responseBody = response.body?.string()
            // The answer's headers, name to its values.
            val responseHeaders = HashMap<String, List<String>>()
            for (name in response.headers.names()) {
                responseHeaders[name] = ArrayList(response.headers(name))
            }
            return Response(
                response.code,
                response.message,
                responseHeaders,
                responseBody,
                response.request.url.toString()
            )
        }
    }
}

// The channel's working half: owns the one-time extractor
// setup and runs each "extract" call on a background thread
// (extraction is network work; the platform thread must
// never wait on it), answering the Dart result on the main
// thread when the work lands.
object ClipperExtractor {

    // The background lane extractions run on: ONE thread, so
    // two extractions never interleave their page fetches.
    private val executor = Executors.newSingleThreadExecutor()

    // Posts a finished result back onto the main thread,
    // where MethodChannel results must be answered.
    private val mainHandler = Handler(Looper.getMainLooper())

    // True once NewPipe.init has run: the extractor is a
    // process-wide singleton and is set up exactly once.
    @Volatile
    private var initialized = false

    // Sets the extractor up on first use (double-checked:
    // the volatile read is the fast path, the synchronized
    // block the guarantee). The OkHttp client carries
    // generous timeouts — YouTube's player answers can be
    // slow on a weak connection, and a timeout here would
    // read as a network failure, so it must mean a REAL
    // dead connection, never a slow one.
    private fun ensureInitialized() {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            // The shared HTTP client for every extractor ask.
            val client = OkHttpClient.Builder()
                .connectTimeout(30, TimeUnit.SECONDS)
                .readTimeout(30, TimeUnit.SECONDS)
                .writeTimeout(30, TimeUnit.SECONDS)
                .build()
            NewPipe.init(ClipperOkHttpDownloader(client))
            initialized = true
        }
    }

    // Answers one "extract" channel call for [videoId]: the
    // extraction runs on the background lane; the result is
    // answered on the main thread, as a success map or as a
    // named error (see the file header for the codes).
    fun extract(videoId: String?, result: MethodChannel.Result) {
        // No id, no extraction: a named refusal, never a
        // crash on an empty question.
        if (videoId.isNullOrEmpty()) {
            result.error("unavailable", "No video id was given", null)
            return
        }
        executor.execute {
            try {
                // The extraction itself (may throw — mapped
                // to its named error just below).
                val payload = extractBlocking(videoId)
                mainHandler.post { result.success(payload) }
            } catch (error: Throwable) {
                // The failure's named code and real words.
                val code = errorCodeFor(error)
                val message = error.message ?: error.toString()
                mainHandler.post { result.error(code, message, null) }
            }
        }
    }

    // Answers one "extractChannel" channel call for the
    // channel [url] names (wave 86): the channel's facts
    // and its recent videos, on the same background lane
    // and under the same named errors as "extract" (see
    // the file header). The payload:
    //   {"name", "avatarUrl", "subscriberCount",
    //    "videos": [ {"url", "title", "durationSeconds",
    //                 "viewCount", "thumbnailUrl",
    //                 "live", "short"}, ... ]}
    // A count the extractor could not state is -1 (Dart
    // shows no count rather than a wrong one); a live
    // item's length is its stated -1, with "live"
    // carrying the reason.
    fun extractChannel(url: String?, result: MethodChannel.Result) {
        // No URL, no extraction: a named refusal, never
        // a crash on an empty question.
        if (url.isNullOrEmpty()) {
            result.error("unavailable", "No channel link was given", null)
            return
        }
        executor.execute {
            try {
                // The extraction itself (may throw — mapped
                // to its named error just below).
                val payload = extractChannelBlocking(url)
                mainHandler.post { result.success(payload) }
            } catch (error: Throwable) {
                // The failure's named code and real words.
                val code = errorCodeFor(error)
                val message = error.message ?: error.toString()
                mainHandler.post { result.error(code, message, null) }
            }
        }
    }

    // The channel extraction itself, on the background
    // lane: fetch the channel's page of facts through
    // the extractor, then read its VIDEOS tab's first
    // page of items — the recent videos the channel
    // screen lists. Facts a read cannot state are read
    // under their own guards (the video path's
    // thumbnail habit): a missing avatar or a hidden
    // subscriber count must never fail the whole fetch.
    private fun extractChannelBlocking(url: String): Map<String, Any?> {
        ensureInitialized()
        // The YouTube service and this channel's
        // extractor, addressed by the URL Dart built
        // (handle, /channel/, /c/ and /user/ forms all
        // resolve through the service's link handler).
        val service = NewPipe.getService(ServiceList.YouTube.serviceId)
        val extractor = service.getChannelExtractor(url)
        // The fetch: this is the call that refuses the
        // unreachable ones (a terminated channel, a link
        // that names nothing) — its exceptions are
        // mapped by errorCodeFor.
        extractor.fetchPage()

        // The channel's picture: the widest avatar the
        // extractor offered, or "" when it offered none
        // (the header then shows the name's initial).
        val avatarUrl = try {
            extractor.avatars.maxByOrNull { it.width }?.url ?: ""
        } catch (ignored: Exception) {
            ""
        }
        // The subscriber count, or -1 when the channel
        // hides it / the extractor could not state it.
        val subscriberCount = try {
            extractor.subscriberCount
        } catch (ignored: Exception) {
            -1L
        }

        // The videos tab: the channel's tabs as link
        // handlers — the one whose content filters name
        // "videos" is the recent-videos list. A channel
        // whose tabs cannot be read answers with an
        // empty list (Dart says so plainly) rather than
        // failing the facts that DID land.
        val tabs = try {
            extractor.tabs
        } catch (ignored: Exception) {
            emptyList()
        }
        val videosTab = tabs.firstOrNull {
            it.contentFilters.contains("videos")
        } ?: tabs.firstOrNull { it.url.contains("/videos") }

        // The tab's first page of items, as plain maps:
        // stream items only (a stray channel or playlist
        // entry is not a downloadable video), capped at
        // the page the extractor answered (and never
        // more than 30 rows — one screen's worth).
        val videos = ArrayList<Map<String, Any?>>()
        if (videosTab != null) {
            val tabExtractor = service.getChannelTabExtractor(videosTab)
            tabExtractor.fetchPage()
            for (item in tabExtractor.initialPage.items) {
                if (item !is StreamInfoItem) continue
                // The item's picture: the widest thumbnail
                // offered, or "" (the row then shows its
                // placeholder).
                val thumbnailUrl = try {
                    item.thumbnails.maxByOrNull { it.width }?.url ?: ""
                } catch (ignored: Exception) {
                    ""
                }
                // Whether the item is a broadcast rather
                // than a finished video.
                val streamType = item.streamType
                videos.add(
                    mapOf(
                        "url" to (item.url ?: ""),
                        "title" to (item.name ?: ""),
                        // Seconds; a live item states -1.
                        "durationSeconds" to item.duration,
                        // -1 when YouTube states none.
                        "viewCount" to item.viewCount,
                        "thumbnailUrl" to thumbnailUrl,
                        "live" to (streamType == StreamType.LIVE_STREAM ||
                            streamType == StreamType.AUDIO_LIVE_STREAM),
                        "short" to item.isShortFormContent
                    )
                )
                if (videos.size >= 30) break
            }
        }

        // The payload Dart's fetchChannel reads.
        return mapOf(
            "name" to (extractor.name ?: ""),
            "avatarUrl" to avatarUrl,
            "subscriberCount" to subscriberCount,
            "videos" to videos
        )
    }

    // The extraction itself, on the background lane: fetch
    // the video's page of facts through the extractor, then
    // read off everything Dart's confirm card and quality
    // pairing need — the facts, and every offered stream as
    // a plain map (see streamMap / audioStreamMap).
    private fun extractBlocking(videoId: String): Map<String, Any?> {
        ensureInitialized()
        // The YouTube service and this video's extractor.
        // The extractor is addressed by URL: the watch page
        // the id names.
        val service = NewPipe.getService(ServiceList.YouTube.serviceId)
        val extractor =
            service.getStreamExtractor("https://www.youtube.com/watch?v=$videoId")
        // The fetch: this is the call that refuses the
        // unplayable ones (private, age-restricted, paid) —
        // its exceptions are mapped by errorCodeFor.
        extractor.fetchPage()

        // A stream still broadcasting has no finished file
        // to download: named as a live stream, like the old
        // engine named it. (A FINISHED live replay reports
        // POST_LIVE_STREAM and flows on as a normal video.)
        val streamType = extractor.streamType
        if (streamType == StreamType.LIVE_STREAM ||
            streamType == StreamType.AUDIO_LIVE_STREAM
        ) {
            throw LiveStreamException()
        }

        // Every offered stream, in the three families Dart's
        // pairing thinks in: single-file (muxed), picture
        // only, sound only.
        val streams = ArrayList<Map<String, Any?>>()
        for (stream in extractor.videoStreams) {
            streams.add(videoStreamMap(stream, "muxed"))
        }
        for (stream in extractor.videoOnlyStreams) {
            streams.add(videoStreamMap(stream, "videoOnly"))
        }
        for (stream in extractor.audioStreams) {
            streams.add(audioStreamMap(stream))
        }

        // The video's picture for the confirm card: the
        // widest thumbnail the extractor offered, or "" when
        // it offered none (the card then shows no picture).
        // A thumbnail failure must never fail the fetch, so
        // it is read under its own guard.
        val thumbnailUrl = try {
            extractor.thumbnails.maxByOrNull { it.width }?.url ?: ""
        } catch (ignored: Exception) {
            ""
        }

        // The payload Dart's fetchInfo reads. Length is in
        // seconds; a video whose length the extractor could
        // not state answers 0, which Dart shows as "no
        // length" rather than a wrong one. The view count
        // (wave 88) rides along for the Fact card: the
        // extractor's own -1 for an unstated count, which
        // Dart carries as "no count" the same way.
        return mapOf(
            "title" to (extractor.name ?: ""),
            "author" to (extractor.uploaderName ?: ""),
            "durationSeconds" to maxOf(0L, extractor.length),
            "viewCount" to extractor.viewCount,
            "thumbnailUrl" to thumbnailUrl,
            "streams" to streams
        )
    }

    // One picture-carrying stream (muxed or picture-only) as
    // the plain map Dart's candidate facts are built from.
    // The size is the stream's stated content length, 0 when
    // the extractor could not state one (Dart then shows no
    // size rather than a wrong one).
    private fun videoStreamMap(stream: VideoStream, kind: String): Map<String, Any?> {
        // The stream's format (its container's facts).
        val format = stream.format
        return mapOf(
            "itag" to stream.itag,
            "url" to (stream.url ?: ""),
            "kind" to kind,
            // The container's suffix IS Dart's container name
            // ("mp4", "webm").
            "container" to (format?.suffix ?: ""),
            // The picture codec ("avc1…", "vp09…", "av01…").
            "videoCodec" to (stream.codec ?: ""),
            // A muxed stream's sound codec is not stated
            // separately by the extractor; it follows the
            // container's family (AAC inside MP4, Opus
            // inside WebM). Dart's pairing never reads a
            // muxed candidate's sound codec — pairs are
            // built from separate parts — so this is a fact
            // for the record, not a pairing input.
            "audioCodec" to if (kind == "muxed") {
                if (format?.suffix == "webm") "opus" else "mp4a.40.2"
            } else {
                ""
            },
            "width" to stream.width,
            "height" to stream.height,
            // The picture bitrate, in bits per second.
            "bitrateBps" to stream.bitrate,
            "sizeBytes" to contentLengthOf(stream.itagItem?.contentLength),
            // Picture streams carry no sound-track marking.
            "isDefaultAudio" to false
        )
    }

    // One sound-only stream as the plain map Dart's
    // candidate facts are built from.
    private fun audioStreamMap(stream: AudioStream): Map<String, Any?> {
        // The stream's format (its container's facts).
        val format = stream.format
        // The track's kind: the video's own original track —
        // or an unmarked one — counts as the default a pair
        // should take; a dubbed, described or secondary
        // track does not.
        val trackType = stream.audioTrackType
        return mapOf(
            "itag" to stream.itag,
            "url" to (stream.url ?: ""),
            "kind" to "audioOnly",
            "container" to (format?.suffix ?: ""),
            "videoCodec" to "",
            // The sound codec ("mp4a…" for AAC, "opus").
            "audioCodec" to (stream.codec ?: ""),
            "width" to 0,
            "height" to 0,
            // The extractor states a sound stream's bitrate
            // in KILObits per second; Dart's facts are bits
            // per second, so it is scaled here.
            "bitrateBps" to stream.averageBitrate * 1000,
            "sizeBytes" to contentLengthOf(stream.itagItem?.contentLength),
            "isDefaultAudio" to
                (trackType == null || trackType == AudioTrackType.ORIGINAL)
        )
    }

    // A stated content length as Dart's size fact: the
    // extractor's unknown marker (and any non-positive
    // answer) becomes 0, "not stated".
    private fun contentLengthOf(stated: Long?): Long {
        val value = stated ?: -1L
        return if (value > 0) value else 0L
    }

    // The channel error CODE for a failure the extraction
    // threw: the specific extractor refusals first (each is
    // a fact about the video or YouTube's gatekeeping), then
    // the network's own failures, then anything else as a
    // general extraction failure whose message Dart shows.
    // Dart owns the plain-words sentence for every code
    // (clipperExceptionFor), so the user reads one voice.
    private fun errorCodeFor(error: Throwable): String {
        return when (error) {
            // Our own live-stream refusal (see extractBlocking).
            is LiveStreamException -> "liveStream"
            // YouTube demands a captcha / a not-a-bot check:
            // the app cannot complete either, and says so.
            is ReCaptchaException, is SignInConfirmNotBotException -> "captcha"
            // Age-restricted: needs a signed-in viewer.
            is AgeRestrictedContentException -> "ageRestricted"
            // Paid or members-only / premium-only content.
            is PaidContentException,
            is YoutubeMusicPremiumContentException -> "paid"
            // Blocked in the viewer's country.
            is GeographicRestrictionException -> "geoBlocked"
            // Private, deleted, or otherwise not available.
            is PrivateContentException,
            is ContentNotAvailableException -> "unavailable"
            // The network itself failed: no connection, a
            // socket that never opened, an answer that never
            // arrived.
            is IOException -> "network"
            // Any other extractor refusal: Dart shows its
            // real message under a general failure.
            is ExtractionException -> "extractFailed"
            else -> "extractFailed"
        }
    }

    // The live-stream refusal extractBlocking throws: a
    // plain marker exception, mapped to the "liveStream"
    // code by errorCodeFor like the extractor's own kinds.
    private class LiveStreamException :
        Exception("This video is a live stream that has not finished.")
}
