import Foundation
import Testing
@testable import VDLCore

struct SitesTests {
    // Real messages from yt-dlp 2026.10.26.
    static let ageGate = "ERROR: [youtube] 1Nn9Mgh1Iyw: Sign in to confirm your age. This video may be inappropriate for some users. Use --cookies-from-browser or --cookies for the authentication."
    static let botCheck = "ERROR: [youtube] jNQXAC9IVRw: Sign in to confirm you’re not a bot. This helps protect our community. Use --cookies-from-browser or --cookies for the authentication."
    static let forbidden = "ERROR: unable to download video data: HTTP Error 403: Forbidden"

    @Test func classifiesRealErrors() {
        #expect(Sites.isPlayerClientError(Self.forbidden))
        #expect(!Sites.isLoginError(Self.forbidden))
        #expect(Sites.isLoginError(Self.ageGate))
        #expect(!Sites.isPlayerClientError(Self.ageGate))
        #expect(Sites.isLoginError(Self.botCheck))
        #expect(!Sites.isLoginError("ERROR: [youtube] x: Video unavailable"))
    }

    @Test func errorSummaryIsTheLastErrorLine() {
        let stderr = "WARNING: [youtube] No title found\n\(Self.forbidden)\n"
        #expect(Sites.errorSummary(stderr) == Self.forbidden)
        #expect(Sites.errorSummary("something odd\n\n") == "something odd")
    }

    @Test func vimeoRewrite() {
        #expect(Sites.vimeoPlayerURL("https://vimeo.com/123") == "https://player.vimeo.com/video/123")
        #expect(Sites.vimeoPlayerURL("http://www.vimeo.com/123/abc") == "https://player.vimeo.com/video/123")
        #expect(Sites.vimeoPlayerURL("https://vimeo.com/channels/x") == "https://vimeo.com/channels/x")
        #expect(Sites.vimeoPlayerURL(YT) == YT)
    }

    @Test func videoIDFromLinks() {
        #expect(Sites.videoID(from: YT) == "abc123")
        #expect(Sites.videoID(from: "https://www.youtube.com/watch?list=PL1&v=QtqM8g6kbTo&t=5") == "QtqM8g6kbTo")
        #expect(Sites.videoID(from: "https://youtu.be/QtqM8g6kbTo?si=x") == "QtqM8g6kbTo")
        #expect(Sites.videoID(from: "https://www.youtube.com/shorts/Ab_c-1") == "Ab_c-1")
        #expect(Sites.videoID(from: "https://player.vimeo.com/video/987654321?h=x") == "987654321")
        #expect(Sites.videoID(from: VM) == "987654321")
        #expect(Sites.videoID(from: "https://example.com/page?v=1") == nil)
    }

    @Test func onlyYouTubeGetsPlayerClients() {
        #expect(Sites.playerClients(for: "https://youtu.be/x").count == 5)
        #expect(Sites.playerClients(for: VM) == [nil])
    }
}

struct BatchFileTests {
    @Test func parsesCommentsBlanksAndFragments() {
        let text = "# a header comment\n\nhttps://vimeo.com/111\n   # indented comment\n#https://vimeo.com/222\n"
            + "  https://vimeo.com/333   # trailing comment\nhttps://vimeo.com/444#t=30s\n"
            + "https://vimeo.com/555\r\n\t\nhttps://vimeo.com/666"
        #expect(BatchFile.parse(text) == [
            .init(url: "https://vimeo.com/111", line: 3),
            .init(url: "https://vimeo.com/333", line: 6),
            .init(url: "https://vimeo.com/444#t=30s", line: 7),
            .init(url: "https://vimeo.com/555", line: 8),
            .init(url: "https://vimeo.com/666", line: 10),
        ])
    }

    @Test func marksDoneInPlace() throws {
        let date = DateComponents(calendar: .current, year: 2026, month: 10, day: 31).date!
        let text = "# keep\nhttps://vimeo.com/1\r\n  https://vimeo.com/2  # note\n"
        #expect(BatchFile.markingDone(text, line: 3, url: "https://vimeo.com/2", date: date)
                == "# keep\nhttps://vimeo.com/1\r\n# done 2026-10-31:   https://vimeo.com/2  # note\n")
        #expect(BatchFile.markingDone(text, line: 2, url: "https://vimeo.com/2", date: date) == nil)
        #expect(BatchFile.markingDone(text, line: 9, url: "https://vimeo.com/2", date: date) == nil)

        let file = try Stub().dir.appendingPathComponent("links.txt")
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        #expect(try BatchFile.markDone(at: file, line: 2, url: "https://vimeo.com/1", date: date))
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix("# keep\n# done 2026-10-31: https://vimeo.com/1\r\n"))
        let perms = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(perms == 0o640)
    }
}

struct TranscriptTests {
    @Test func cleansVttAndDedupes() {
        let vtt = """
        WEBVTT
        Kind: captions
        Language: en

        00:00:00.000 --> 00:00:02.000 align:start position:0%
        hello<00:00:00.500><c> world</c>

        00:00:02.000 --> 00:00:04.000
        hello world
        <i>second</i> line
        12
        """
        #expect(Transcript.plainText(fromSubtitles: vtt) == "hello world\nsecond line\n")
        #expect(Transcript.plainText(fromSubtitles: "WEBVTT\n\n") == "")
    }
}

struct ProgressTests {
    @Test func parsesTemplateLines() {
        let p = DownloadProgress(line: "[vdl-progress] downloading|440|NA|880.0|3957.79|NA|NA")
        #expect(p == DownloadProgress(status: "downloading", downloadedBytes: 440, totalBytes: 880, speed: 3957.79))
        #expect(p?.fraction == 0.5)
        #expect(DownloadProgress(line: "[vdl-progress] finished|1|1|NA|NA|NA|18|A | B")?.title == "A | B")
        #expect(DownloadProgress(line: "[vdl-progress] finished|1|1|NA|NA|NA|18|NA")?.title == nil)
        #expect(DownloadProgress(line: "[download] 50%") == nil)
        #expect(DownloadProgress(line: "[vdl-progress] too|few") == nil)
    }
}

struct VideoInfoTests {
    /// The stub's -J output: a YouTube-shaped video with h264, VP9 and AV1 at
    /// 1080p, AAC and Opus audio, uploaded English subtitles and auto captions.
    static func fixture() throws -> VideoInfo {
        let text = try String(contentsOf: stubDir.appendingPathComponent("info.json"), encoding: .utf8)
            .replacingOccurrences(of: "__DIR__", with: "file:///stub")
            .replacingOccurrences(of: "__URL__", with: YT)
        return try VideoInfo(json: Data(text.utf8))
    }

    @Test func readsTheDetails() throws {
        let info = try Self.fixture()
        #expect(info.title == "A Stub Video About Nothing")
        #expect(info.uploader == "Stub Channel")
        #expect(info.duration == 754)
        #expect(info.heights == [1080, 720, 480, 360, 240, 144])  // not the 90px storyboard
        #expect(info.subtitles == ["en"])                         // not live_chat
        #expect(info.englishSubtitles == ["en"])
        #expect(info.autoCaptions)
        #expect(!info.isLive)
        #expect(info.playlistCount == nil)
    }

    @Test func picksASmallThumbnail() throws {
        #expect(try Self.fixture().thumbnail?.absoluteString == "file:///stub/thumb.jpg")
    }

    @Test func estimatesSizeTheWayTheSelectorPicks() throws {
        let info = try Self.fixture()
        // Best: AV1 1080p (listed last of the 1080s) + Opus (listed last of the audio).
        #expect(info.estimatedSize(DownloadOptions()) == Int64(70_000_000 + 11_800_000))
        // Editable, capped at 720: h264 720p + AAC.
        #expect(info.estimatedSize(DownloadOptions(maxHeight: 720, editable: true)) == Int64(48_000_000 + 12_200_000))
        #expect(info.estimatedSize(DownloadOptions(mode: .audio)) == Int64(754 * 245_000 / 8))
        #expect(info.estimatedSize(DownloadOptions(mode: .transcript)) == nil)
        #expect(info.estimatedSize(DownloadOptions(formatOverride: "18")) == nil)
    }

    /// Shaped like a 4K YouTube video: H.264 stops at 1080p, VP9 and AV1 go to 2160p.
    static func fourK(h264: Bool = true) -> VideoInfo {
        typealias F = VideoInfo.Format
        func v(_ id: String, _ h: Int, _ c: String, _ size: Int64) -> F {
            F(id: id, height: h, vcodec: c, acodec: nil, hasVideo: true, hasAudio: false, size: size)
        }
        var formats = [F(id: "140", height: nil, vcodec: nil, acodec: "mp4a.40.2", hasVideo: false, hasAudio: true, size: 10),
                       F(id: "251", height: nil, vcodec: nil, acodec: "opus", hasVideo: false, hasAudio: true, size: 9)]
        if h264 { formats += [v("136", 720, "avc1.4d401f", 300), v("137", 1080, "avc1.640028", 500)] }
        formats += [v("248", 1080, "vp9", 400), v("313", 2160, "vp9", 2000), v("401", 2160, "av01.0.12M.08", 1500)]
        return VideoInfo(uploader: "TED", duration: 1158, heights: [2160, 1080, 720], subtitles: ["en"], formats: formats)
    }

    @Test func picksTheWayTheSelectorDoes() {
        let info = Self.fourK()
        #expect(info.pick(DownloadOptions())?.video.id == "401")       // last listed of the tallest
        #expect(info.pick(DownloadOptions())?.audio?.id == "251")
        let editable = info.pick(DownloadOptions(editable: true))
        #expect(editable?.video.id == "137")
        #expect(editable?.audio?.id == "140")
        #expect(info.estimatedSize(DownloadOptions(editable: true)) == 510)
        #expect(info.pick(DownloadOptions(maxHeight: 1080))?.video.id == "248")
        // No H.264 at all: the selector falls back to the best of anything.
        #expect(Self.fourK(h264: false).pick(DownloadOptions(editable: true))?.video.id == "401")
        #expect(info.pick(DownloadOptions(mode: .audio)) == nil)
    }

    @Test func detailsSayWhatWillDownload() throws {
        let info = Self.fourK()
        let size = { (n: Int64) in "~" + VideoInfo.sizeText(n) }
        #expect(info.summary(for: DownloadOptions()).text == "TED · 19:18 · up to 2160p · English subtitles · \(size(1509))")
        #expect(info.summary(for: DownloadOptions(editable: true)).text
                == "TED · 19:18 · up to 2160p · 1080p in H.264 · English subtitles · \(size(510))")
        #expect(info.summary(for: DownloadOptions(maxHeight: 1080)).text.contains("up to 2160p · 1080p · "))
        #expect(info.summary(for: DownloadOptions(maxHeight: 720, editable: true)).text.contains("up to 2160p · 720p in H.264 · "))
        #expect(info.summary(for: DownloadOptions(editable: true)).warnings.isEmpty)

        let noH264 = Self.fourK(h264: false).summary(for: DownloadOptions(editable: true))
        #expect(noH264.text.contains("up to 2160p · English"))
        #expect(noH264.warnings == ["no H.264: gets AV1"])

        // The stub's 1080p video, as QA 1a saw it: nothing is held back.
        let stub = try Self.fixture().summary(for: DownloadOptions(editable: true))
        #expect(stub.text.hasPrefix("Stub Channel · 12:34 · up to 1080p · English subtitles · ~"))
        #expect(stub.warnings.isEmpty)
        #expect(try Self.fixture().summary(for: DownloadOptions(mode: .transcript)).text == "Stub Channel · 12:34 · English subtitles")
    }

    @Test func codecNames() {
        #expect(VideoInfo.codecName("avc1.640028") == "H.264")
        #expect(VideoInfo.codecName("hvc1.2.4.L153") == "H.265")
        #expect(VideoInfo.codecName("vp09.00.51.08") == "VP9")
        #expect(VideoInfo.codecName("av01.0.12M.10") == "AV1")
        #expect(VideoInfo.codecName("theora") == "theora")
        #expect(VideoInfo.codecName(nil) == nil)
    }

    @Test func regionalEnglishSubtitlesAreNotPickedUp() throws {
        let info = try VideoInfo(json: Data(#"{"subtitles": {"en-US": [], "de": []}}"#.utf8))
        #expect(info.englishSubtitles.isEmpty)
        #expect(info.otherEnglishSubtitles == ["en-US"])
    }

    @Test func playlist() throws {
        let info = try VideoInfo(json: Data(#"{"_type": "playlist", "title": "P", "entries": [{"id": "a"}, {"id": "b"}]}"#.utf8))
        #expect(info.playlistCount == 2)
        #expect(info.heights.isEmpty)
    }

    @Test func sitesWithoutCodecs() throws {
        // Vimeo-style HLS: no codecs, so a height means video+audio, no height means audio.
        let info = try VideoInfo(json: Data(#"{"formats": [{"format_id": "hls-a"}, {"format_id": "hls-720", "height": 720}]}"#.utf8))
        #expect(info.heights == [720])
        #expect(info.formats.map(\.hasAudio) == [true, true])
    }

    @Test func oldSavedOptionsStillLoad() throws {
        let o = try JSONDecoder().decode(DownloadOptions.self, from: Data(#"{"mode": "audio", "editable": true}"#.utf8))
        #expect(o == DownloadOptions(mode: .audio, editable: true))
    }
}
