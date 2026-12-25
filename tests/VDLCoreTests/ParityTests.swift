import Foundation
import Testing
@testable import VDLCore

/// bin/vdl and VDLCore are two implementations of the same rules. Each case
/// runs both against the stub and requires identical yt-dlp argv, apart from
/// the flags only the app adds. A change to either side that isn't mirrored in
/// the other fails here.
struct ParityTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let bash: [String]
        let options: DownloadOptions
        var url = YT
        var env: [String: String] = [:]
        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(name: "default video", bash: [], options: DownloadOptions()),
        Case(name: "-e -q 1080", bash: ["-e", "-q", "1080"], options: DownloadOptions(maxHeight: 1080, editable: true)),
        Case(name: "-q 720", bash: ["-q", "720"], options: DownloadOptions(maxHeight: 720)),
        Case(name: "-f override", bash: ["-f", "bv*[height<=720]+ba", "-e"],
             options: DownloadOptions(editable: true, formatOverride: "bv*[height<=720]+ba")),
        Case(name: "-s", bash: ["-s"], options: DownloadOptions(saveSRT: true)),
        Case(name: "-e -q 720 -s", bash: ["-e", "-q", "720", "-s"],
             options: DownloadOptions(maxHeight: 720, editable: true, saveSRT: true)),
        Case(name: "-a -s", bash: ["-a", "-s"], options: DownloadOptions(mode: .audio, saveSRT: true)),
        Case(name: "-a", bash: ["-a"], options: DownloadOptions(mode: .audio)),
        Case(name: "-t", bash: ["-t"], options: DownloadOptions(mode: .transcript)),
        Case(name: "-c -p", bash: ["-c", "brave", "-p"], options: DownloadOptions(cookiesFromBrowser: "brave", wholePlaylist: true)),
        Case(name: "-w rewrites Vimeo", bash: ["-w", "secret"], options: DownloadOptions(videoPassword: "secret"), url: VM),
        Case(name: "non-YouTube", bash: [], options: DownloadOptions(), url: VM),
        Case(name: "403 retries through clients", bash: [], options: DownloadOptions(), env: ["STUB_FAIL": "2"]),
        Case(name: "missing format retries", bash: ["-e"], options: DownloadOptions(editable: true),
             env: ["STUB_FAIL": "1", "STUB_ERR": "ERROR: [youtube] abc123: Requested format is not available"]),
        Case(name: "age gate stops at once", bash: [], options: DownloadOptions(),
             env: ["STUB_FAIL": "9", "STUB_ERR": "ERROR: [youtube] abc123: Sign in to confirm your age."]),
        Case(name: "all clients 403", bash: [], options: DownloadOptions(), env: ["STUB_FAIL": "9"]),
    ]

    @Test(arguments: cases)
    func sameArgvAsBash(_ c: Case) async throws {
        let bash = try Stub(), swift = try Stub()
        try bash.runBash(c.bash + ["-o", swift.out.path, c.url], c.env)
        _ = try? await swift.downloader(c.env).download(c.url, options: c.options, to: swift.out)

        let expected = bash.calls()
        let actual = swift.calls().map(normalized)
        #expect(!expected.isEmpty)
        #expect(actual == expected.map(normalized))
    }
}
