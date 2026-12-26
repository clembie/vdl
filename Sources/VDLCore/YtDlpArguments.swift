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

    /// Flags the app adds that bin/vdl doesn't, with how many values each takes.
    public static let appOnlyFlags: [String: Int] = [
        "--progress-template": 1, "--print": 1, "--no-quiet": 0, "--ffmpeg-location": 1, "--js-runtimes": 1,
    ]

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
            let args = ["-f", formatSelector(o), "--merge-output-format", "mp4",
                        "--embed-metadata", "--embed-subs", "--sub-langs", "en,en-orig"]
            // --embed-subs deletes the subtitle file once it's in the mp4, unless
            // --write-subs was asked for explicitly.
            return o.saveSRT ? args + ["--write-subs", "--convert-subs", "srt"] : args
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

    /// Progress and final-path lines for the app, plus where ffmpeg and deno are
    /// (an app launched from Finder has no Homebrew on its PATH).
    public static func appArguments(_ o: DownloadOptions, ffmpegDirectory: URL?, deno: URL? = nil) -> [String] {
        var args = ["--progress-template", progressTemplate]
        // With --skip-download there's no media file to report; transcripts are
        // collected from the staging directory instead.
        // --print implies --quiet, which would leave the log with only warnings
        // and errors; --no-quiet brings yt-dlp's normal output back.
        if o.mode != .transcript { args += ["--print", "after_move:\(fileTag)%(filepath)s", "--no-quiet"] }
        if let dir = ffmpegDirectory { args += ["--ffmpeg-location", dir.path] }
        return args + runtimeArguments(deno: deno)
    }

    /// YouTube sends JavaScript challenges; yt-dlp solves them with deno, which
    /// it would otherwise look for on the PATH.
    public static func runtimeArguments(deno: URL?) -> [String] {
        deno.map { ["--js-runtimes", "deno:\($0.path)"] } ?? []
    }

    /// Details for a link without downloading it: one JSON object on stdout.
    /// --flat-playlist keeps a playlist link to one quick request (entries are
    /// listed, not resolved). No player client: nothing is downloaded, so the
    /// 403s that the client order works around don't arise.
    public static func info(url: String, options o: DownloadOptions, deno: URL? = nil) -> [String] {
        var args = ["-J", "--flat-playlist", "--no-playlist"] + runtimeArguments(deno: deno)
        if let browser = o.cookiesFromBrowser, !browser.isEmpty { args += ["--cookies-from-browser", browser] }
        if let password = o.videoPassword, !password.isEmpty { args += ["--video-password", password] }
        return args + [url]
    }

    /// One yt-dlp call for one URL, in bin/vdl's argument order.
    public static func build(url: String, options o: DownloadOptions, directory: URL,
                             client: String?, ffmpegDirectory: URL? = nil, deno: URL? = nil) -> [String] {
        common + ["-o", directory.path + "/" + outputName] + modeArguments(o) + extraArguments(o)
            + clientArguments(client) + appArguments(o, ffmpegDirectory: ffmpegDirectory, deno: deno) + [url]
    }
}
