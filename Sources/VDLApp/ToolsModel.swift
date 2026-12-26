import AppKit
import CoreMedia
import Observation
import VideoToolbox
import VDLCore

/// One tool as the Tools row shows it.
struct ToolSummary: Equatable {
    var name: String
    var tool: LocatedTool?
    var version: String?

    /// "yt-dlp 2026.12.12 (updated)"
    var label: String {
        guard let tool else { return "no \(name)" }
        return [name, version, "(\(tool.source.label))"].compactMap { $0 }.joined(separator: " ")
    }
}

extension ToolSource {
    var label: String {
        switch self {
        case .custom: return "your folder"
        case .development: return "development"
        case .updated: return "updated"
        case .bundled: return "built in"
        case .system: return "installed"
        }
    }
}

/// The tools VDL uses, and keeping yt-dlp and deno current (VDLCore's
/// ToolUpdater). Updates only happen in VDL.app; `make app` uses Homebrew's.
@MainActor @Observable
final class ToolsModel {
    var ytDlp = ToolSummary(name: "yt-dlp")
    var deno = ToolSummary(name: "deno")
    var ffmpeg = ToolSummary(name: "ffmpeg")
    /// "AV1: hardware", "AV1: software (dav1d)"
    var av1: String?
    var isChecking = true
    var isUpdating = false
    /// The last update's result, or what it's doing now.
    var status: String?
    var statusIsError = false

    var autoUpdate: Bool { didSet { defaults.set(autoUpdate, forKey: "toolsAutoUpdate") } }
    private(set) var lastCheck: Date? { didSet { defaults.set(lastCheck, forKey: "toolsLastCheck") } }

    @ObservationIgnored private let queue: DownloadQueue
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var scheduler: Task<Void, Never>?

    init(queue: DownloadQueue) {
        self.queue = queue
        autoUpdate = defaults.object(forKey: "toolsAutoUpdate") as? Bool ?? true
        lastCheck = defaults.object(forKey: "toolsLastCheck") as? Date
        refresh()
        if inApp { scheduleDailyChecks() }
    }

    /// Updates apply to VDL.app only; running from the repo uses Homebrew's tools.
    var inApp: Bool { ToolLocator.current().appBundle != nil }

    /// A tool VDL can't work without is missing.
    var problem: String? {
        if ytDlp.tool == nil {
            return inApp ? "yt-dlp is missing from VDL.app. Reinstall VDL."
                : "yt-dlp not found. Install it with `brew install yt-dlp` (or the repo's install.sh)."
        }
        if ffmpeg.tool == nil {
            return "No ffmpeg: needed to merge video and audio (`brew install ffmpeg`)."
        }
        return nil
    }

    /// "Last checked today at 09:41"
    var lastCheckText: String? {
        lastCheck.map { "Last checked " + $0.formatted(.relative(presentation: .named)) }
    }

    // MARK: Finding

    func refresh() {
        isChecking = true
        Task {
            let found = await Task.detached { Self.find() }.value
            (ytDlp, deno, ffmpeg, av1) = (found.ytDlp, found.deno, found.ffmpeg, found.av1)
            isChecking = false
        }
    }

    nonisolated private static func find() -> (ytDlp: ToolSummary, deno: ToolSummary, ffmpeg: ToolSummary, av1: String?) {
        let locator = ToolLocator.current()
        func summary(_ name: String, _ tool: LocatedTool?, _ args: [String]) -> ToolSummary {
            let version = tool?.version ?? tool.flatMap { firstLine($0.url, args) }.flatMap { ToolVersion.parse($0, tool: name) }
            return ToolSummary(name: name, tool: tool, version: version)
        }
        let ffmpegTool = locator.ffmpeg()
        var av1: String?
        if VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) {
            av1 = "AV1: hardware"
        } else if let ffmpeg = ffmpegTool?.url {
            av1 = FFmpegFeatures.hasDav1d(decoders: output(ffmpeg, ["-hide_banner", "-decoders"]))
                ? "AV1: software (dav1d)" : "AV1: no decoder"
        }
        return (summary("yt-dlp", locator.ytDlp(), ["--version"]), summary("deno", locator.deno(), ["--version"]),
                summary("ffmpeg", ffmpegTool, ["-version"]), av1)
    }

    nonisolated private static func firstLine(_ tool: URL, _ args: [String]) -> String? {
        output(tool, args).split(whereSeparator: \.isNewline).first.map(String.init)
    }

    nonisolated private static func output(_ tool: URL, _ args: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = tool
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Updating

    /// Checks for new versions of yt-dlp and deno and installs them. Waits for
    /// a download in progress to finish, and holds the queue meanwhile.
    func checkForUpdates() async {
        guard inApp, !isUpdating else { return }
        isUpdating = true
        statusIsError = false
        defer { isUpdating = false }
        if queue.isDownloading { status = "Waiting for the current download to finish…" }
        while queue.isDownloading { try? await Task.sleep(for: .seconds(1)) }
        queue.isHeld = true
        defer { queue.isHeld = false }

        let updater = ToolUpdater(locator: .current())
        var done: [String] = [], failed: [String] = []
        for (name, update) in [("yt-dlp", updater.updateYtDlp), ("deno", updater.updateDeno)] {
            status = "Checking \(name)…"
            do {
                if case .updated(_, let to) = try await update() { done.append("\(name) updated to \(to)") }
            } catch {
                failed.append("\(name): \(error.localizedDescription)")
            }
        }
        lastCheck = Date()
        statusIsError = !failed.isEmpty
        status = (done + failed).isEmpty ? "Up to date" : (done + failed).joined(separator: " · ")
        refresh()
    }

    /// Back to the copies inside VDL.app.
    func useBundled() {
        guard !isUpdating else { return }
        do {
            try ToolUpdater(locator: .current()).reset()
            status = "Using the built-in yt-dlp and deno"
            statusIsError = false
        } catch {
            status = "Couldn't remove the updated copies: \(error.localizedDescription)"
            statusIsError = true
        }
        refresh()
    }

    /// Shortly after launch, then hourly: check if a day has passed since the last check.
    private func scheduleDailyChecks() {
        scheduler = Task {
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                if autoUpdate, ToolUpdater.isDue(lastCheck: lastCheck) { await checkForUpdates() }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }
}
