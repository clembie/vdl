import Foundation

/// Where a tool was found.
public enum ToolSource: String, Codable, Sendable {
    /// The folder chosen in settings (`Tools.customDirectory`).
    case custom
    /// VDL_TOOLS_DIR, for development (e.g. tests/stub).
    case development
    /// A newer copy the app downloaded into Application Support (ToolUpdater).
    case updated
    /// Inside VDL.app.
    case bundled
    /// Installed on the Mac: ~/.local/bin (install.sh), Homebrew.
    case system
}

public struct LocatedTool: Equatable, Sendable {
    /// Symlinks resolved, so a running tool keeps using its own files when an
    /// update switches `current` to a new version.
    public var url: URL
    public var source: ToolSource
    /// Known without running the tool: an updated copy's folder name, or the
    /// bundled versions file. nil otherwise.
    public var version: String?
}

/// Finds yt-dlp, deno and ffmpeg.
///
/// An app launched from Finder doesn't get the shell's PATH, so this looks in
/// known places. A `custom` folder replaces all of them, so a bad path fails
/// loudly instead of silently using a different copy. Otherwise:
/// `development` first, then (only inside VDL.app) the updated copies and the
/// bundled ones, then ~/.local/bin and Homebrew. Running from the repo
/// (`make app`) never uses the app's updated copies.
public struct ToolLocator: Sendable {
    public var custom: URL?
    public var development: URL?
    /// The running VDL.app, or nil when running from the repo.
    public var appBundle: URL?
    /// ~/Library/Application Support/VDL. Updated copies live in its `bin`.
    public var support: URL
    public var systemDirectories: [URL]

    public init(custom: URL? = nil, development: URL? = nil, appBundle: URL? = nil, support: URL,
                systemDirectories: [URL] = []) {
        self.custom = custom
        self.development = development
        self.appBundle = appBundle
        self.support = support
        self.systemDirectories = systemDirectories
    }

    /// The locator for this process: settings, environment and Bundle.main.
    public static func current() -> ToolLocator {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        let bundle = Bundle.main.bundleURL
        return ToolLocator(
            custom: Tools.customDirectory,
            development: ProcessInfo.processInfo.environment["VDL_TOOLS_DIR"].map { URL(fileURLWithPath: $0) },
            appBundle: bundle.pathExtension == "app" ? bundle : nil,
            support: defaultSupportDirectory,
            systemDirectories: [home.appendingPathComponent(".local/bin"), home.appendingPathComponent(".deno/bin"),
                                URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")])
    }

    /// ~/Library/Application Support/VDL, or VDL_SUPPORT_DIR (for trying
    /// updates without touching the real copies).
    public static var defaultSupportDirectory: URL {
        if let dir = ProcessInfo.processInfo.environment["VDL_SUPPORT_DIR"] { return URL(fileURLWithPath: dir) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VDL")
    }

    // MARK: Layout

    /// Updated copies: bin/<tool>/<version>/…, with bin/<tool>/current
    /// pointing at the one in use.
    public var managedBin: URL { support.appendingPathComponent("bin") }

    /// yt-dlp's folder build in the app: the launcher plus `_internal`. It
    /// lives in Resources because it mixes code with data files.
    public var bundledYtDlp: URL? { appBundle?.appendingPathComponent("Contents/Resources/yt-dlp/yt-dlp_macos") }
    public var helpers: URL? { appBundle?.appendingPathComponent("Contents/Helpers") }

    /// Versions of the bundled tools, written by build-app.sh:
    /// {"yt-dlp": "2026.12.12", "deno": "2.9.10", "ffmpeg": "9.0.2"}.
    public var bundledVersions: [String: String] {
        guard let url = appBundle?.appendingPathComponent("Contents/Resources/tool-versions.json"),
              let data = try? Data(contentsOf: url),
              let versions = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return versions
    }

    // MARK: Lookup

    public func ytDlp() -> LocatedTool? {
        locate(name: "yt-dlp", managed: ("yt-dlp", "yt-dlp_macos"), bundled: bundledYtDlp)
    }

    public func deno() -> LocatedTool? {
        locate(name: "deno", managed: ("deno", "deno"), bundled: helpers?.appendingPathComponent("deno"))
    }

    public func ffmpeg() -> LocatedTool? {
        locate(name: "ffmpeg", managed: nil, bundled: helpers?.appendingPathComponent("ffmpeg"))
    }

    /// The copy the updater last installed, if it's still there.
    public func updated(_ tool: String, executable: String) -> LocatedTool? {
        let dir = managedBin.appendingPathComponent(tool)
        guard let version = try? FileManager.default.destinationOfSymbolicLink(
            atPath: dir.appendingPathComponent("current").path) else { return nil }
        let url = dir.appendingPathComponent(version).appendingPathComponent(executable)
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return LocatedTool(url: url, source: .updated, version: (version as NSString).lastPathComponent)
    }

    private func locate(name: String, managed: (tool: String, executable: String)?, bundled: URL?) -> LocatedTool? {
        if let custom { return executable(custom.appendingPathComponent(name), .custom) }
        if let development, let t = executable(development.appendingPathComponent(name), .development) { return t }
        if appBundle != nil {
            let inApp = bundled.flatMap { executable($0, .bundled, version: bundledVersions[name]) }
            if let managed, let copy = updated(managed.tool, executable: managed.executable) {
                // After an app update the bundled copy can be the newer one.
                if let inApp, let a = inApp.version, let b = copy.version, ToolVersion.isNewer(a, than: b) {
                    return inApp
                }
                return copy
            }
            if let inApp { return inApp }
        }
        for dir in systemDirectories {
            if let t = executable(dir.appendingPathComponent(name), .system) { return t }
        }
        return nil
    }

    private func executable(_ url: URL, _ source: ToolSource, version: String? = nil) -> LocatedTool? {
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return LocatedTool(url: url.resolvingSymlinksInPath(), source: source, version: version)
    }
}

/// Compares versions like "2026.12.12", "2026.12.12.1" and "2.9.10" by their
/// numbers. A leading "v" or "stable@" is ignored.
public enum ToolVersion {
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let (x, y) = (numbers(a), numbers(b))
        for i in 0..<max(x.count, y.count) {
            let (p, q) = (i < x.count ? x[i] : 0, i < y.count ? y[i] : 0)
            if p != q { return p > q }
        }
        return false
    }

    static func numbers(_ s: String) -> [Int] {
        s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    }

    /// The version from a tool's own report: "2026.12.12" (yt-dlp --version),
    /// "deno 2.9.10 (stable, …)", "ffmpeg version 9.0.2 Copyright …".
    public static func parse(_ firstLine: String, tool: String) -> String? {
        let words = firstLine.split(separator: " ").map(String.init)
        switch tool {
        case "deno": return words.count > 1 ? words[1] : nil
        case "ffmpeg": return words.count > 2 && words[1] == "version" ? words[2] : nil
        default: return words.first
        }
    }
}

/// What an ffmpeg can do, from `ffmpeg -decoders`.
public enum FFmpegFeatures {
    /// dav1d decodes AV1 in software, on Macs without an AV1 hardware decoder (M1, M2).
    public static func hasDav1d(decoders: String) -> Bool {
        decoders.split(whereSeparator: \.isNewline).contains { $0.split(separator: " ").dropFirst().first == "libdav1d" }
    }
}

/// The tools for this process; see ToolLocator.
public enum Tools {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _customDirectory: URL?

    /// A folder that replaces every other place tools are looked for.
    public static var customDirectory: URL? {
        get { lock.withLock { _customDirectory } }
        set { lock.withLock { _customDirectory = newValue } }
    }

    public static var ytDlp: URL? { ToolLocator.current().ytDlp()?.url }
    public static var ffmpeg: URL? { ToolLocator.current().ffmpeg()?.url }
    public static var deno: URL? { ToolLocator.current().deno()?.url }
}
