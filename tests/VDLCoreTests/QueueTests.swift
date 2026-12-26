import Foundation
import Testing
@testable import VDLCore

@MainActor
struct QueueTests {
    let stub: Stub
    init() throws { stub = try Stub() }

    func queue(_ env: [String: String] = [:], store: URL? = nil, logs: URL? = nil) -> DownloadQueue {
        DownloadQueue(storeURL: store, logDirectory: logs) { stub.downloader(env) }
    }

    var logs: URL { stub.dir.appendingPathComponent("logs") }

    @Test func heldQueueStartsNothingUntilReleased() async {
        let q = queue()
        q.isHeld = true
        let item = q.add([YT], options: DownloadOptions(), directory: stub.out)[0]
        try? await Task.sleep(for: .milliseconds(300))
        #expect(item.state == .queued)
        #expect(stub.calls().isEmpty)
        q.isHeld = false
        await q.waitUntilIdle()
        #expect(item.state == .done)
    }

    @Test func eachDownloadWritesALogFile() async throws {
        let q = queue(logs: logs)
        let item = q.add([YT], options: DownloadOptions(), directory: stub.out)[0]
        await q.waitUntilIdle()
        let file = try #require(item.logFile)
        #expect(file.lastPathComponent.contains(/^\d{8}-\d{6}-abc123\.log$/))
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.hasPrefix("# "))
        #expect(text.contains("$ \(stubYtDlp.path) --no-playlist"))  // the exact call
        #expect(text.contains("[info] id1: Downloading"))            // yt-dlp's normal output
        #expect(text.contains("— saved \(stub.out.path)/Title [id1].mp4"))
        #expect(!text.contains("\n[vdl-progress]"))                   // progress lines aren't logged
    }

    @Test func logFilesHideTheVideoPassword() async throws {
        let q = queue(["STUB_FAIL": "1"], logs: logs)
        let item = q.add([VM], options: DownloadOptions(videoPassword: "s3cret pass"), directory: stub.out)[0]
        await q.waitUntilIdle()
        let file = try #require(item.logFile)
        #expect(file.lastPathComponent.hasSuffix("-987654321.log"))
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("--video-password '<hidden>'"))
        #expect(!text.contains("s3cret"))
        #expect(text.contains("— failed: ERROR: HTTP Error 403: Forbidden"))
        #expect(!item.log.joined().contains("s3cret"))
    }

    @Test func oldLogFilesAreDeleted() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        let old = logs.appendingPathComponent("20250101-000000-old.log")
        let new = logs.appendingPathComponent("20261225-000000-new.log")
        for f in [old, new] { fm.createFile(atPath: f.path, contents: Data()) }
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-31 * 24 * 3600)], ofItemAtPath: old.path)
        _ = queue(logs: logs)
        #expect(!fm.fileExists(atPath: old.path))
        #expect(fm.fileExists(atPath: new.path))
    }

    @Test func fetchesDetailsForNewLinks() async {
        let q = queue(["STUB_SLEEP": "30"])   // downloads hang; -J still answers
        let items = q.add([YT, VM, "https://vimeo.com/2"], options: DownloadOptions(), directory: stub.out)
        for _ in 0..<100 where items.contains(where: { $0.info == nil }) { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(items.map { $0.info?.title } == Array(repeating: "A Stub Video About Nothing", count: 3))
        #expect(items[1].displayTitle == "A Stub Video About Nothing")
        // Two at a time, so they may finish in either order.
        #expect(Set(stub.calls(info: true).compactMap { $0.last }) == [YT, VM, "https://vimeo.com/2"])
        q.cancelAll()
        await q.waitUntilIdle()
    }

    @Test func detailsFailingDoesNotStopTheDownload() async {
        let q = queue(["STUB_INFO_ERR": SitesTests.ageGate])
        let item = q.add([YT], options: DownloadOptions(), directory: stub.out)[0]
        await q.waitUntilIdle()
        #expect(item.infoError == .needsLogin(SitesTests.ageGate))
        #expect(item.state == .done)
    }

    @Test func retryWithLoginsFetchesDetailsAgain() async {
        let q = queue(["STUB_INFO_ERR": SitesTests.ageGate, "STUB_FAIL": "1", "STUB_ERR": SitesTests.ageGate])
        let item = q.add([YT], options: DownloadOptions(), directory: stub.out)[0]
        await q.waitUntilIdle()
        q.retry(item, cookiesFrom: "brave")
        await q.waitUntilIdle()
        #expect(stub.calls(info: true).count == 2)
        #expect(stub.calls(info: true).last?.contains("brave") == true)
    }

    @Test func detailsAndSubtitlesAreSaved() async {
        let store = stub.dir.appendingPathComponent("queue.json")
        let first = queue(["STUB_SUBS": "1"], store: store)
        first.add([YT], options: DownloadOptions(saveSRT: true), directory: stub.out)
        await first.waitUntilIdle()

        let second = DownloadQueue(storeURL: store, fetchesInfo: false) { stub.downloader() }
        #expect(second.items[0].info?.heights.first == 1080)
        #expect(second.items[0].subtitles.map(\.lastPathComponent) == ["Title [id1].en.srt"])
        #expect(second.items[0].options.saveSRT)
    }

    @Test func downloadsInOrderAndReportsResults() async {
        let q = queue()
        let items = q.add([YT, VM], options: DownloadOptions(), directory: stub.out)
        await q.waitUntilIdle()
        #expect(items.map(\.state) == [.done, .done])
        #expect(items[0].title == "Stub|Title")
        #expect(items[0].part == 1)
        #expect(items[0].output?.lastPathComponent == "Title [id1].mp4")
        #expect(stub.calls().map { $0.last } == [YT, VM])
        #expect(!q.hasActiveItems)
    }

    @Test func skipsLinksAlreadyWaiting() async {
        let q = queue(["STUB_SLEEP": "1"])
        q.add([YT], options: DownloadOptions(), directory: stub.out)
        #expect(q.add([YT, VM], options: DownloadOptions(), directory: stub.out).map(\.url) == [VM])
        q.cancelAll()
        await q.waitUntilIdle()
    }

    @Test func needsLoginThenRetryWithBrowser() async {
        let q = queue(["STUB_FAIL": "1", "STUB_ERR": SitesTests.ageGate])
        let item = q.add([YT], options: DownloadOptions(), directory: stub.out)[0]
        await q.waitUntilIdle()
        #expect(item.state == .needsLogin(SitesTests.ageGate))
        #expect(item.canRetry)

        q.retry(item, cookiesFrom: "brave")
        await q.waitUntilIdle()
        #expect(item.state == .done)
        #expect(stub.calls().last?.contains("brave") == true)
    }

    @Test func failureDoesNotStopTheQueue() async {
        let q = queue(["STUB_FAIL": "1", "STUB_ERR": "ERROR: gone"])
        let items = q.add([VM, "https://vimeo.com/2"], options: DownloadOptions(), directory: stub.out)
        await q.waitUntilIdle()
        #expect(items.map(\.state) == [.failed("ERROR: gone"), .done])
        #expect(items[0].log.contains("ERROR: gone"))
    }

    @Test func cancelRunningAndQueued() async throws {
        let q = queue(["STUB_SLEEP": "30"])
        let items = q.add([YT, VM], options: DownloadOptions(), directory: stub.out)
        try await Task.sleep(for: .milliseconds(200))
        #expect(items[0].state == .running)
        q.cancel(items[1])
        q.cancel(items[0])
        await q.waitUntilIdle()
        #expect(items.map(\.state) == [.cancelled, .cancelled])
    }

    @Test func savedQueueResumesAfterRelaunch() async throws {
        let store = stub.dir.appendingPathComponent("queue.json")
        let first = queue(["STUB_SLEEP": "30"], store: store)
        let items = first.add([YT, VM], options: DownloadOptions(mode: .audio), directory: stub.out)
        try await Task.sleep(for: .milliseconds(200))
        first.cancel(items[1])          // stays cancelled
        first.stopForQuit()             // quit while items[0] is downloading
        await first.waitUntilIdle()
        #expect(items[0].state == .cancelled)

        let second = queue(store: store)
        await second.waitUntilIdle()
        #expect(second.items.map(\.url) == [YT, VM])
        #expect(second.items.map(\.state) == [.done, .cancelled])
        #expect(second.items[0].options.mode == .audio)
        #expect(second.items[0].output?.pathExtension == "mp3")
    }

    @Test func titleFromFileName() {
        #expect(DownloadQueue.title(fromFileName: URL(fileURLWithPath: "/x/Blood_and_Black_Lace_1964 [1JRm5tBNJCg].mp4"))
                == "Blood and Black Lace 1964")
        #expect(DownloadQueue.title(fromFileName: URL(fileURLWithPath: "/x/Talk [abc].en.txt")) == "Talk")
    }
}

struct LinksTests {
    @Test func extractsFromListsAndProse() {
        let text = """
        # my list
        https://youtu.be/a
        Watch this (https://vimeo.com/123). Also <https://www.youtube.com/watch?v=b>, ok?
        # https://youtu.be/commented
        youtu.be/c   # bare, with a note
        https://youtu.be/a
        not a link, and neither is file.txt
        https://en.wikipedia.org/wiki/Foo_(bar)
        """
        #expect(Links.extract(from: text) == [
            "https://youtu.be/a", "https://vimeo.com/123", "https://www.youtube.com/watch?v=b",
            "https://youtu.be/c", "https://en.wikipedia.org/wiki/Foo_(bar)",
        ])
    }
}
