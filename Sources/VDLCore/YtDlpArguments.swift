import Foundation

/// Builds yt-dlp argv the way bin/vdl does. The parity tests run both against
/// the stub yt-dlp and compare the results, ignoring only `appOnlyFlags`.
public enum YtDlpArguments {
    public static let common = ["--no-playlist", "--restrict-filenames", "--newline", "--progress"]
    public static let outputName = "%(title).200B [%(id)s].%(ext)s"

    /// Machine-readable lines the app parses. yt-dlp prints both on stdout.
    public static let progressTag = "[vdl-progress] "
    public static let fileTag = "[vdl-file] "
    static let progressTemplate = "download:\(progressTag)%(progress.status)s|%(progress.downloaded_bytes)s|"
        + "%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s|%(info.format_id)s|"
        + "%(info.title)s"

    /// Flags the app adds that bin/vdl doesn't, each taking one value.
    public static let appOnlyFlags: Set<String> = ["--progress-template", "--print", "--ffmpeg-location"]

    /// Compose the format selector from -f / -q / -e rather than letting the
    /// last flag win. Height filter and codec preference are independent choices.
    public static func formatSelector(_ o: DownloadOptions) -> String {
        if let override = o.formatOverride, !override.isEmpty { return override }
        let h = o.maxHeight.map { "[height<=\($0)]" } ?? ""
        if o.editable {
            // Prefer h264 video + aac audio. The trailing unrestricted branches
            // keep the download from failing outright when a source has no h264
            // at all -- you get the file rather than an error.
            return "bv*[vcodec^=avc1]\(h)+ba[acodec^=mp4a]/bv*[vcodec^=avc1]\(h)+ba/b[vcodec^=avc1]\(h)/bv*\(h)+ba/b\(h)"
        }
        return "bv*\(h)+ba/b\(h)"
    }

    /// Subtitles are "en,en-orig", never "en.*": a wildcard pulls dozens of
    /// auto-translations and trips YouTube's rate limit.
    public static func modeArguments(_ o: DownloadOptions) -> [String] {
        switch o.mode {
        case .audio:
            return ["-x", "--audio-format", "mp3", "--audio-quality", "0", "--embed-metadata"]
        case .transcript:
            return ["--skip-download", "--write-subs", "--write-auto-subs",
                    "--sub-langs", "en,en-orig", "--convert-subs", "srt"]
        case .video:
            return ["-f", formatSelector(o), "--merge-output-format", "mp4",
                    "--embed-metadata", "--embed-subs", "--sub-langs", "en,en-orig"]
        }
    }

    /// bin/vdl's EXTRA array, in the order -c, -p, -w.
    public static func extraArguments(_ o: DownloadOptions) -> [String] {
        var args: [String] = []
        if let browser = o.cookiesFromBrowser, !browser.isEmpty { args += ["--cookies-from-browser", browser] }
        if o.wholePlaylist { args += ["--yes-playlist"] }
        if let password = o.videoPassword, !password.isEmpty { args += ["--video-password", password] }
        return args
    }

    public static func clientArguments(_ client: String?) -> [String] {
        guard let client else { return [] }
        return ["--extractor-args", "youtube:player_client=\(client)"]
    }

    /// Progress and final-path lines for the app, plus ffmpeg's location (an app
    /// launched from Finder has no Homebrew on its PATH).
    public static func appArguments(_ o: DownloadOptions, ffmpegDirectory: URL?) -> [String] {
        var args = ["--progress-template", progressTemplate]
        // With --skip-download there's no media file to report; transcripts are
        // collected from the staging directory instead.
        if o.mode != .transcript { args += ["--print", "after_move:\(fileTag)%(filepath)s"] }
        if let dir = ffmpegDirectory { args += ["--ffmpeg-location", dir.path] }
        return args
    }

    /// One yt-dlp call for one URL, in bin/vdl's argument order.
    public static func build(url: String, options o: DownloadOptions, directory: URL,
                             client: String?, ffmpegDirectory: URL? = nil) -> [String] {
        common + ["-o", directory.path + "/" + outputName] + modeArguments(o) + extraArguments(o)
            + clientArguments(client) + appArguments(o, ffmpegDirectory: ffmpegDirectory) + [url]
    }
}
