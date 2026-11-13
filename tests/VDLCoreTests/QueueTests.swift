import Foundation
import Testing
@testable import VDLCore

@MainActor
struct QueueTests {
    let stub: Stub
    init() throws { stub = try Stub() }

    func queue(_ env: [String: String] = [:], store: URL? = nil) -> DownloadQueue {
        DownloadQueue(storeURL: store) { stub.downloader(env) }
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
