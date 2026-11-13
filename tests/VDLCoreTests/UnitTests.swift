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
