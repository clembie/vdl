import Foundation
import Testing
@testable import VDLCore

struct DownloaderTests {
    @Test func videoReportsTheFinalFile() async throws {
        let stub = try Stub()
        let result = try await stub.downloader().download(YT, options: DownloadOptions(), to: stub.out)
        #expect(result.files == [stub.out.appendingPathComponent("Title [id1].mp4")])
        #expect(FileManager.default.fileExists(atPath: result.files[0].path))
    }

    @Test func audioReportsTheMp3() async throws {
        let stub = try Stub()
        let result = try await stub.downloader().download(YT, options: DownloadOptions(mode: .audio), to: stub.out)
        #expect(result.files.map(\.lastPathComponent) == ["Title [id1].mp3"])
    }

    @Test func progressAndAttemptsAreReported() async throws {
        let stub = try Stub(), log = EventLog()
        _ = try await stub.downloader(["STUB_FAIL": "1"]).download(YT, options: DownloadOptions(), to: stub.out, onEvent: { log.record($0) })
        let progress = log.events.compactMap { if case .progress(let p) = $0 { p } else { nil } }
        #expect(progress.first == DownloadProgress(status: "downloading", downloadedBytes: 500, totalBytes: 1000,
                                                   speed: 250.5, eta: 2, formatID: "137", title: "Stub|Title"))
        #expect(progress.first?.fraction == 0.5)
        let attempts = log.events.compactMap { if case .attempt(let c, _) = $0 { c } else { nil } }
        #expect(attempts == ["default,mweb", "mweb"])
        #expect(log.events.contains { if case .retrying("default,mweb") = $0 { true } else { false } })
    }

    /// --print implies --quiet in yt-dlp; without --no-quiet the log would hold
    /// only warnings and errors (QA, 2026-12-25).
    @Test func theLogKeepsYtDlpsNormalOutput() async throws {
        let stub = try Stub(), log = EventLog()
        _ = try await stub.downloader().download(YT, options: DownloadOptions(), to: stub.out, onEvent: { log.record($0) })
        let lines = log.events.compactMap { if case .output(_, let line) = $0 { line } else { nil } }
        #expect(lines.contains { $0.hasPrefix("[info] ") })
        let call = try #require(stub.calls().first)
        #expect(call.contains("--no-quiet"))
        // The parity tests drop it without swallowing the next argument (the URL).
        #expect(normalized(call) == normalized(call.filter { $0 != "--no-quiet" }))
    }

    @Test func ageGateThrowsNeedsLogin() async throws {
        let stub = try Stub()
        let age = "ERROR: [youtube] abc123: Sign in to confirm your age. This video may be inappropriate for some users."
        await #expect(throws: VDLError.needsLogin(age)) {
            try await stub.downloader(["STUB_FAIL": "9", "STUB_ERR": age]).download(YT, options: DownloadOptions(), to: stub.out)
        }
        #expect(stub.calls().count == 1)
    }

    @Test func otherErrorsFailWithoutRetrying() async throws {
        let stub = try Stub()
        let gone = "ERROR: [youtube] abc123: Video unavailable"
        await #expect(throws: VDLError.failed(gone)) {
            try await stub.downloader(["STUB_FAIL": "9", "STUB_ERR": gone]).download(YT, options: DownloadOptions(), to: stub.out)
        }
        #expect(stub.calls().count == 1)
    }

    @Test func transcriptsLandInTheOutputDirectory() async throws {
        let stub = try Stub(), fm = FileManager.default
        try fm.createDirectory(at: stub.out, withIntermediateDirectories: true)
        try "1\n00:00:00,000 --> 00:00:01,000\nold\n".write(to: stub.out.appendingPathComponent("old.srt"), atomically: true, encoding: .utf8)

        let result = try await stub.downloader(["STUB_SUBS": "1"]).download(YT, options: DownloadOptions(mode: .transcript), to: stub.out)

        let txt = stub.out.appendingPathComponent("Title [id1].en.txt")
        #expect(result.transcripts == [txt])
        #expect(try String(contentsOf: txt, encoding: .utf8) == "hello world\n")
        #expect(fm.fileExists(atPath: stub.out.appendingPathComponent("Title [id1].en.srt").path))
        #expect(!fm.fileExists(atPath: stub.out.appendingPathComponent("old.txt").path))
        #expect(try fm.contentsOfDirectory(atPath: stub.out.path).allSatisfy { !$0.hasPrefix(".vdl-tmp.") })
    }

    @Test func failedTranscriptLeavesNoStagingDirectory() async throws {
        let stub = try Stub()
        _ = try? await stub.downloader(["STUB_FAIL": "9", "STUB_ERR": "ERROR: gone"])
            .download(VM, options: DownloadOptions(mode: .transcript), to: stub.out)
        #expect(try FileManager.default.contentsOfDirectory(atPath: stub.out.path).isEmpty)
    }

    @Test func cancellingStopsTheProcess() async throws {
        let stub = try Stub()
        let task = Task { try await stub.downloader(["STUB_SLEEP": "30"]).download(YT, options: DownloadOptions(), to: stub.out) }
        try await Task.sleep(for: .milliseconds(300))
        let start = Date()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func srtIsKeptNextToTheVideo() async throws {
        let stub = try Stub()
        let result = try await stub.downloader(["STUB_SUBS": "1"])
            .download(YT, options: DownloadOptions(saveSRT: true), to: stub.out)
        #expect(result.subtitles == [stub.out.appendingPathComponent("Title [id1].en.srt")])
    }

    @Test func srtIsOnlyReportedWhenAskedFor() async throws {
        let stub = try Stub()
        let result = try await stub.downloader(["STUB_SUBS": "1"]).download(YT, options: DownloadOptions(), to: stub.out)
        #expect(result.subtitles.isEmpty)
    }

    @Test func infoReadsTheDetails() async throws {
        let stub = try Stub()
        let info = try await stub.downloader().info(YT, options: DownloadOptions(cookiesFromBrowser: "brave"))
        #expect(info.title == "A Stub Video About Nothing")
        #expect(info.heights.first == 1080)
        #expect(stub.calls(info: true) == [["-J", "--flat-playlist", "--no-playlist", "--cookies-from-browser", "brave", YT]])
        #expect(stub.calls().isEmpty)
    }

    @Test func infoUsesTheVimeoPlayerURLWithAPassword() async throws {
        let stub = try Stub()
        _ = try await stub.downloader().info(VM, options: DownloadOptions(videoPassword: "pw"))
        #expect(stub.calls(info: true).first?.suffix(3) == ["--video-password", "pw", "https://player.vimeo.com/video/987654321"])
    }

    @Test func infoClassifiesErrors() async throws {
        let stub = try Stub()
        await #expect(throws: VDLError.needsLogin(SitesTests.ageGate)) {
            try await stub.downloader(["STUB_INFO_ERR": SitesTests.ageGate]).info(YT, options: DownloadOptions())
        }
        await #expect(throws: VDLError.failed("ERROR: [vimeo] 1: Video does not exist")) {
            try await stub.downloader(["STUB_INFO_ERR": "ERROR: [vimeo] 1: Video does not exist"]).info(VM, options: DownloadOptions())
        }
    }
}
