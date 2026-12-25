import AppKit
import Observation
import UniformTypeIdentifiers
import VDLCore

enum Quality: Int, CaseIterable, Identifiable {
    case best = 0, p2160 = 2160, p1440 = 1440, p1080 = 1080, p720 = 720, p480 = 480

    var id: Int { rawValue }
    var displayName: String { self == .best ? "Best" : "\(rawValue)p" }
    var maxHeight: Int? { self == .best ? nil : rawValue }
}

/// Browsers yt-dlp can borrow login cookies from (its --cookies-from-browser names).
enum Browser: String, CaseIterable, Identifiable {
    case none = "", safari, chrome, brave, firefox, edge

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .none: return "None"
        case .safari: return "Safari"
        case .chrome: return "Chrome"
        case .brave: return "Brave"
        case .firefox: return "Firefox"
        case .edge: return "Edge"
        }
    }

    static func named(_ name: String?) -> Browser? { name.flatMap(Browser.init(rawValue:)) }
}

extension DownloadMode {
    var displayName: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .video: return "film"
        case .audio: return "music.note"
        case .transcript: return "text.quote"
        }
    }
}

extension DownloadOptions {
    /// "Video · 1080p · editable · .srt · Brave logins"
    var summary: String {
        var parts = [mode.displayName]
        if mode == .video {
            parts.append(maxHeight.map { "\($0)p" } ?? "best")
            if editable { parts.append("editable") }
            if saveSRT { parts.append(".srt") }
        }
        if let browser = Browser.named(cookiesFromBrowser) { parts.append("\(browser.displayName) logins") }
        return parts.joined(separator: " · ")
    }
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    // Settings for links added next, persisted
    var mode: DownloadMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    var quality: Quality { didSet { defaults.set(quality.rawValue, forKey: "quality") } }
    var editable: Bool { didSet { defaults.set(editable, forKey: "editable") } }
    var saveSRT: Bool { didSet { defaults.set(saveSRT, forKey: "saveSRT") } }
    var browser: Browser { didSet { defaults.set(browser.rawValue, forKey: "browser") } }
    var outputDirectory: URL { didSet { defaults.set(outputDirectory.path, forKey: "outputDirectory") } }

    var linkText = ""
    /// A short message under the link field, e.g. "No links found in the clipboard."
    var notice: String?
    /// yt-dlp / ffmpeg as found at launch; nil while checking.
    var toolStatus: (text: String, isError: Bool)?

    let queue: DownloadQueue

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    var options: DownloadOptions {
        DownloadOptions(mode: mode, maxHeight: quality.maxHeight, editable: editable,
                        cookiesFromBrowser: browser == .none ? nil : browser.rawValue, saveSRT: saveSRT)
    }

    init() {
        mode = DownloadMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .video
        quality = Quality(rawValue: defaults.integer(forKey: "quality")) ?? .best
        editable = defaults.object(forKey: "editable") as? Bool ?? true
        saveSRT = defaults.bool(forKey: "saveSRT")
        browser = Browser(rawValue: defaults.string(forKey: "browser") ?? "") ?? .none
        // Same default as the command-line tool.
        outputDirectory = defaults.string(forKey: "outputDirectory").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        // VDL_QUEUE_FILE: a separate queue for development, e.g. against tests/stub
        // (with VDL_TOOLS_DIR pointing there).
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let store = ProcessInfo.processInfo.environment["VDL_QUEUE_FILE"].map { URL(fileURLWithPath: $0) }
            ?? support.appendingPathComponent("VDL/queue.json")
        // VDL_LOG_DIR: `make app` points it at sandbox/logs, next to make try's logs.
        let logs = ProcessInfo.processInfo.environment["VDL_LOG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Logs/VDL")
        queue = DownloadQueue(storeURL: store, logDirectory: logs)
        checkTools()
    }

    // MARK: Adding links

    /// From the link field.
    func addLinkText() {
        if add(text: linkText) > 0 { linkText = "" }
    }

    func pasteLinks() {
        let pb = NSPasteboard.general
        let text = pb.string(forType: .string)
            ?? (pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.absoluteString).joined(separator: "\n")
            ?? ""
        if add(text: text) == 0 { flash("No links found in the clipboard.") }
    }

    /// Dropped or opened: web links, links files (.txt), .webloc files.
    func add(_ urls: [URL]) {
        var lines: [String] = []
        for url in urls {
            if !url.isFileURL {
                lines.append(url.absoluteString)
            } else if url.pathExtension == "webloc" {
                if let plist = NSDictionary(contentsOf: url), let link = plist["URL"] as? String { lines.append(link) }
            } else if let text = try? String(contentsOf: url, encoding: .utf8) {
                lines.append(text)
            }
        }
        if add(text: lines.joined(separator: "\n")) == 0 { flash("No links found.") }
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .internetLocation, .url]
        panel.allowsMultipleSelection = true
        panel.message = "Choose a links file: one link per line, # for comments."
        if panel.runModal() == .OK { add(panel.urls) }
    }

    /// Returns how many links were queued.
    @discardableResult
    private func add(text: String) -> Int {
        let links = Links.extract(from: text)
        guard !links.isEmpty else { return 0 }
        let added = queue.add(links, options: options, directory: outputDirectory).count
        if added < links.count {
            flash(added == 0 ? "Already in the list." : "Added \(added); the rest were already in the list.")
        }
        return links.count
    }

    private func flash(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: Queue actions

    func retryFailed() {
        queue.items.filter(\.canRetry).forEach { queue.retry($0) }
    }

    // MARK: Folders and tools

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = outputDirectory
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { outputDirectory = url }
    }

    func revealOutputDirectory() {
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(outputDirectory)
    }

    func checkTools() {
        toolStatus = nil
        Task {
            toolStatus = await Task.detached { Self.describeTools() }.value
        }
    }

    nonisolated private static func describeTools() -> (text: String, isError: Bool) {
        guard let ytDlp = Tools.ytDlp else {
            return ("yt-dlp not found. Install it with `brew install yt-dlp` (or the repo's install.sh).", true)
        }
        let dir = ytDlp.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let version = (try? run(ytDlp, ["--version"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
        guard Tools.ffmpeg != nil else {
            return ("yt-dlp \(version) in \(dir), but no ffmpeg: needed to merge video and audio (`brew install ffmpeg`).", true)
        }
        return ("yt-dlp \(version) in \(dir)", false)
    }

    nonisolated private static func run(_ tool: URL, _ args: [String]) throws -> String {
        let p = Process(), out = Pipe()
        p.executableURL = tool
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
