import Foundation

/// Downloads one URL the way bin/vdl's download_one does: one yt-dlp call per
/// attempt, moving to the next YouTube player client only for errors another
/// client can fix.
public struct Downloader: Sendable {
    public enum Event: Sendable {
        /// Starting an attempt; client is nil for non-YouTube sites.
        case attempt(client: String?)
        /// The attempt with this client failed with a player-client error; the next one follows.
        case retrying(failedClient: String)
        case progress(DownloadProgress)
        /// Every line yt-dlp prints, for a log view.
        case output(YtDlpProcess.Stream, String)
    }

    public struct Result: Equatable, Sendable {
        /// Final media files (video and audio modes).
        public var files: [URL]
        /// Plain-text transcripts (transcript mode); the .srt sits next to each.
        public var transcripts: [URL]
    }

    public var ytDlp: URL
    public var ffmpegDirectory: URL?
    /// Replaces the inherited environment for yt-dlp when set.
    public var environment: [String: String]?

    public init(ytDlp: URL, ffmpegDirectory: URL? = nil, environment: [String: String]? = nil) {
        self.ytDlp = ytDlp
        self.ffmpegDirectory = ffmpegDirectory
        self.environment = environment
    }

    /// Uses the yt-dlp and ffmpeg that `Tools` finds.
    public static func located() throws -> Downloader {
        guard let ytDlp = Tools.ytDlp else { throw VDLError.toolNotFound("yt-dlp") }
        return Downloader(ytDlp: ytDlp, ffmpegDirectory: Tools.ffmpeg?.deletingLastPathComponent())
    }

    /// Throws VDLError.needsLogin, VDLError.failed, or CancellationError.
    public func download(_ url: String, options: DownloadOptions, to directory: URL,
                         onEvent: @escaping @Sendable (Event) -> Void = { _ in }) async throws -> Result {
        let url = options.videoPassword?.isEmpty == false ? Sites.vimeoPlayerURL(url) : url
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        // Transcripts are written to a staging directory inside the output
        // directory, so only this run's subtitle files get converted.
        var stage: URL?
        if options.mode == .transcript {
            let dir = directory.appendingPathComponent(".vdl-tmp." + UUID().uuidString.prefix(8))
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            stage = dir
        }
        defer { if let stage { try? fm.removeItem(at: stage) } }

        let files = LockedArray<URL>()
        let clients = Sites.playerClients(for: url)
        var lastStderr = ""
        for (i, client) in clients.enumerated() {
            try Task.checkCancellation()
            onEvent(.attempt(client: client))
            let args = YtDlpArguments.build(url: url, options: options, directory: stage ?? directory,
                                            client: client, ffmpegDirectory: ffmpegDirectory)
            let result = try await YtDlpProcess(executable: ytDlp, environment: environment).run(args) { stream, line in
                if stream == .stdout, let p = DownloadProgress(line: line) {
                    onEvent(.progress(p))
                } else if stream == .stdout, line.hasPrefix(YtDlpArguments.fileTag) {
                    files.append(URL(fileURLWithPath: String(line.dropFirst(YtDlpArguments.fileTag.count))))
                } else {
                    onEvent(.output(stream, line))
                }
            }
            if result.status == 0 {
                let transcripts = try stage.map { try Transcript.finish(stage: $0, into: directory) } ?? []
                return Result(files: files.values, transcripts: transcripts)
            }
            lastStderr = result.stderr
            guard let client, i < clients.count - 1, Sites.isPlayerClientError(result.stderr) else { break }
            onEvent(.retrying(failedClient: client))
        }

        let message = Sites.errorSummary(lastStderr)
        throw Sites.isLoginError(lastStderr) ? VDLError.needsLogin(message) : VDLError.failed(message)
    }
}

final class LockedArray<Element>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []
    func append(_ item: Element) { lock.withLock { items.append(item) } }
    var values: [Element] { lock.withLock { items } }
}
