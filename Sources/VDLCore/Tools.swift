import Foundation

/// Locates yt-dlp and ffmpeg.
///
/// An app launched from Finder doesn't get the shell's PATH, so look in the
/// places installers put them: VDL_TOOLS_DIR (for development), uv/pipx's
/// ~/.local/bin (what install.sh uses), then Homebrew. A user-chosen
/// `customDirectory` replaces all of these, so a bad path fails loudly instead
/// of silently using a different copy.
public enum Tools {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _customDirectory: URL?

    public static var customDirectory: URL? {
        get { lock.withLock { _customDirectory } }
        set { lock.withLock { _customDirectory = newValue } }
    }

    public static var searchDirectories: [URL] {
        if let custom = customDirectory { return [custom] }
        var dirs: [URL] = []
        if let env = ProcessInfo.processInfo.environment["VDL_TOOLS_DIR"] {
            dirs.append(URL(fileURLWithPath: env))
        }
        dirs.append(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin"))
        dirs += ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
        return dirs
    }

    public static func url(for name: String) -> URL? {
        searchDirectories
            .map { $0.appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public static var ytDlp: URL? { url(for: "yt-dlp") }
    public static var ffmpeg: URL? { url(for: "ffmpeg") }
}
