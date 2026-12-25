import Foundation
@testable import VDLCore

let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let stubDir = repoRoot.appendingPathComponent("tests/stub")
let stubYtDlp = stubDir.appendingPathComponent("yt-dlp")
let bashVdl = repoRoot.appendingPathComponent("bin/vdl")

let YT = "https://www.youtube.com/watch?v=abc123"
let VM = "https://vimeo.com/987654321"

/// A temp directory with its own stub log, like tests/run.sh's setup().
struct Stub {
    let dir: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vdl-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    var log: URL { dir.appendingPathComponent("calls.log") }
    var out: URL { dir.appendingPathComponent("out") }

    func environment(_ extra: [String: String] = [:]) -> [String: String] {
        var env = ["STUB_LOG": log.path, "VDL_OUT": out.path, "STUB_FAIL": "0",
                   "PATH": "\(stubDir.path):/usr/bin:/bin", "HOME": dir.path]
        env.merge(extra) { $1 }
        return env
    }

    func downloader(_ extra: [String: String] = [:]) -> Downloader {
        Downloader(ytDlp: stubYtDlp, environment: environment(extra))
    }

    /// Each yt-dlp invocation's argv: downloads, or -J details requests.
    func calls(info: Bool = false) -> [[String]] {
        let file = info ? URL(fileURLWithPath: log.path + ".info") : log
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var calls: [[String]] = [], current: [String] = []
        for line in text.components(separatedBy: "\n").dropLast() {
            if line == "----" { calls.append(current); current = [] } else { current.append(line) }
        }
        return calls
    }

    /// Runs bin/vdl against the stub; returns its exit status.
    @discardableResult
    func runBash(_ args: [String], _ extra: [String: String] = [:]) throws -> Int32 {
        let p = Process()
        p.executableURL = bashVdl
        p.arguments = args
        p.environment = environment(extra)
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
}

/// Drops the flags only the app passes, with their values, and the random part
/// of transcript staging directory names, so argv can be compared.
func normalized(_ call: [String]) -> [String] {
    var out: [String] = [], skip = 0
    for arg in call {
        if skip > 0 { skip -= 1; continue }
        if let values = YtDlpArguments.appOnlyFlags[arg] { skip = values; continue }
        out.append(arg.replacing(/\.vdl-tmp\.[^\/]+/, with: ".vdl-tmp.*"))
    }
    return out
}

final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Downloader.Event] = []
    func record(_ e: Downloader.Event) { lock.withLock { items.append(e) } }
    var events: [Downloader.Event] { lock.withLock { items } }
}
