import Foundation

/// Downloads one URL the way bin/vdl's download_one does: one yt-dlp call per
/// attempt, moving to the next YouTube player client only for errors another
/// client can fix.
public struct Downloader: Sendable {
    public enum Event: Sendable {
        /// Starting an attempt; client is nil for non-YouTube sites. `command`
        /// is the yt-dlp call, for the log, with any password hidden.
        case attempt(client: String?, command: String)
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
        /// .srt files kept next to the video (saveSRT).
        public var subtitles: [URL] = []
    }

    public var ytDlp: URL
    public var ffmpegDirectory: URL?
    /// For YouTube's JavaScript challenges.
    public var deno: URL?
    /// Replaces the inherited environment for yt-dlp when set.
    public var environment: [String: String]?

    public init(ytDlp: URL, ffmpegDirectory: URL? = nil, deno: URL? = nil, environment: [String: String]? = nil) {
        self.ytDlp = ytDlp
        self.ffmpegDirectory = ffmpegDirectory
        self.deno = deno
        self.environment = environment
    }

    /// Uses the tools ToolLocator finds now, so an update applies to the next download.
    public static func located() throws -> Downloader {
        let tools = ToolLocator.current()
        guard let ytDlp = tools.ytDlp()?.url else { throw VDLError.toolNotFound("yt-dlp") }
        return Downloader(ytDlp: ytDlp, ffmpegDirectory: tools.ffmpeg()?.url.deletingLastPathComponent(),
                          deno: tools.deno()?.url)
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
            let args = YtDlpArguments.build(url: url, options: options, directory: stage ?? directory,
                                            client: client, ffmpegDirectory: ffmpegDirectory, deno: deno)
            onEvent(.attempt(client: client, command: Self.command(ytDlp, args)))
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
                let subtitles = options.saveSRT && options.mode == .video ? Self.subtitles(next: files.values) : []
                return Result(files: files.values, transcripts: transcripts, subtitles: subtitles)
            }
            lastStderr = result.stderr
            guard let client, i < clients.count - 1, Sites.isPlayerClientError(result.stderr) else { break }
            onEvent(.retrying(failedClient: client))
        }

        throw Self.error(from: lastStderr)
    }

    /// The link's details from `yt-dlp -J`, without downloading anything.
    /// Throws VDLError.needsLogin, VDLError.failed, or CancellationError.
    public func info(_ url: String, options: DownloadOptions) async throws -> VideoInfo {
        let url = options.videoPassword?.isEmpty == false ? Sites.vimeoPlayerURL(url) : url
        let json = LockedArray<String>()
        let result = try await YtDlpProcess(executable: ytDlp, environment: environment)
            .run(YtDlpArguments.info(url: url, options: options, deno: deno)) { stream, line in
                if stream == .stdout { json.append(line) }
            }
        guard result.status == 0 else { throw Self.error(from: result.stderr) }
        do {
            return try VideoInfo(json: Data(json.values.joined(separator: "\n").utf8))
        } catch {
            throw VDLError.failed("yt-dlp's details for this link couldn't be read.")
        }
    }

    /// The call as a shell line, with the --video-password value hidden.
    static func command(_ tool: URL, _ args: [String]) -> String {
        var out = [tool.path], hide = false
        for arg in args {
            out.append(hide ? "'<hidden>'" : shellQuoted(arg))
            hide = arg == "--video-password"
        }
        return out.joined(separator: " ")
    }

    static func shellQuoted(_ s: String) -> String {
        guard s.isEmpty || s.contains(where: { !($0.isLetter || $0.isNumber || "-_./=:,@+".contains($0)) }) else { return s }
        return "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    static func error(from stderr: String) -> VDLError {
        let message = Sites.errorSummary(stderr)
        return Sites.isLoginError(stderr) ? .needsLogin(message) : .failed(message)
    }

    /// "Title [id].en.srt" next to "Title [id].mp4".
    static func subtitles(next files: [URL]) -> [URL] {
        files.flatMap { file -> [URL] in
            let stem = file.deletingPathExtension().lastPathComponent + "."
            let names = (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)) ?? []
            return names.filter { $0.hasPrefix(stem) && $0.hasSuffix(".srt") }.sorted()
                .map { file.deletingLastPathComponent().appendingPathComponent($0) }
        }
    }
}

final class LockedArray<Element>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []
    func append(_ item: Element) { lock.withLock { items.append(item) } }
    var values: [Element] { lock.withLock { items } }
}
