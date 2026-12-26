import Foundation
import Observation

/// One link in the queue.
@MainActor @Observable
public final class DownloadItem: Identifiable {
    public enum State: Equatable, Sendable {
        case queued
        case running
        case done
        /// Age gate, private or members-only video, bot check: retry with a browser's logins.
        case needsLogin(String)
        case failed(String)
        case cancelled
    }

    public let id: UUID
    public let url: String
    /// Editable while queued; snapshot of the settings when the link was added.
    public var options: DownloadOptions
    public let directory: URL
    public internal(set) var state: State = .queued

    /// The title yt-dlp reported while downloading (see displayTitle).
    public internal(set) var title: String?
    /// Details from `yt-dlp -J`, fetched when the link is added.
    public internal(set) var info: VideoInfo?
    /// Why the details couldn't be fetched (the download may still work).
    public internal(set) var infoError: VDLError?
    public internal(set) var isFetchingInfo = false
    public internal(set) var progress: DownloadProgress?
    /// Streams downloaded so far (a video is usually video, then audio).
    public internal(set) var part = 0
    /// What's happening besides plain progress: "Retrying…", "Finishing…".
    public internal(set) var activity: String?
    public internal(set) var files: [URL] = []
    public internal(set) var transcripts: [URL] = []
    /// .srt files kept next to the video.
    public internal(set) var subtitles: [URL] = []
    /// yt-dlp's output for this item, most recent attempt last; capped.
    public internal(set) var log: [String] = []
    /// The latest run's log on disk, when the queue keeps log files.
    public internal(set) var logFile: URL?

    @ObservationIgnored var task: Task<Downloader.Result, Error>?
    @ObservationIgnored var logWriter: LogFile?
    @ObservationIgnored private var formatIDs: [String] = []

    init(id: UUID = UUID(), url: String, options: DownloadOptions, directory: URL) {
        self.id = id
        self.url = url
        self.options = options
        self.directory = directory
    }

    public var isActive: Bool { state == .queued || state == .running }

    public var canRetry: Bool {
        switch state {
        case .needsLogin, .failed, .cancelled: return true
        default: return false
        }
    }

    /// The finished file, or transcript, to show in Finder.
    public var output: URL? { files.first ?? transcripts.first }

    public var displayTitle: String? { title ?? info?.title }

    /// Waiting or running, with no details yet and no failed attempt at them.
    var needsInfo: Bool { isActive && info == nil && infoError == nil && !isFetchingInfo }

    func reset() {
        state = .queued
        progress = nil
        part = 0
        activity = nil
        formatIDs = []
    }

    /// Adds a line to the in-app log (capped) and the log file.
    func record(_ line: String) {
        log.append(line)
        if log.count > 500 { log.removeFirst(log.count - 500) }
        logWriter?.write(line)
    }

    func apply(_ event: Downloader.Event) {
        guard state == .running else { return }  // a late event after cancel or finish
        switch event {
        case .attempt(let client, let command):
            record(client.map { "— trying player client \($0)" } ?? "— starting")
            record("$ " + command)
        case .retrying(let client):
            activity = "Player client \(client) was refused; trying the next one…"
        case .progress(let p):
            progress = p
            if title == nil { title = p.title }
            if let id = p.formatID, !formatIDs.contains(id) { formatIDs.append(id) }
            part = formatIDs.count
            activity = p.status == "finished" ? "Finishing…" : nil
        case .output(_, let line):
            record(line)
        }
    }
}

/// Downloads links one at a time, in list order. YouTube is quicker to throttle
/// or bot-check parallel downloads, so there's no concurrency.
@MainActor @Observable
public final class DownloadQueue {
    public private(set) var items: [DownloadItem] = []

    @ObservationIgnored private let makeDownloader: @MainActor () throws -> Downloader
    @ObservationIgnored private let storeURL: URL?
    @ObservationIgnored private let logDirectory: URL?
    @ObservationIgnored private let fetchesInfo: Bool
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var infoWorkers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var stopped = false

    /// Details are fetched two at a time, separately from the one-at-a-time
    /// downloads: a -J request takes a few seconds and doesn't download media.
    static let infoConcurrency = 2

    /// Log files older than this are deleted when the queue starts.
    static let logRetention: TimeInterval = 30 * 24 * 3600

    /// `storeURL`: where the queue is saved between launches (nil: not saved).
    /// `logDirectory`: where each download's yt-dlp output is written (nil: not written).
    /// `fetchesInfo`: look up each new link's details (title, thumbnail, sizes).
    /// `makeDownloader` is called per item, so a changed tool setting applies
    /// to the next download.
    public init(storeURL: URL? = nil, logDirectory: URL? = nil, fetchesInfo: Bool = true,
                makeDownloader: @escaping @MainActor () throws -> Downloader = { try Downloader.located() }) {
        self.storeURL = storeURL
        self.logDirectory = logDirectory
        if let logDirectory { LogFile.prune(logDirectory, olderThan: Self.logRetention) }
        self.fetchesInfo = fetchesInfo
        self.makeDownloader = makeDownloader
        load()
    }

    public var hasActiveItems: Bool { items.contains { $0.isActive } }

    /// A download is in progress.
    public var isDownloading: Bool { items.contains { $0.state == .running } }

    /// While true, no new download starts; one in progress finishes. Set while
    /// the tools update, so yt-dlp isn't replaced between a download's attempts.
    public var isHeld = false {
        didSet { if !isHeld { start() } }
    }

    /// Adds links that aren't already waiting or downloading. Returns the new items.
    @discardableResult
    public func add(_ urls: [String], options: DownloadOptions, directory: URL) -> [DownloadItem] {
        let new = urls.filter { url in !items.contains { $0.url == url && $0.isActive } }
            .map { DownloadItem(url: $0, options: options, directory: directory) }
        items += new
        save()
        start()
        fetchInfo()
        return new
    }

    public func cancel(_ item: DownloadItem) {
        switch item.state {
        case .queued: item.state = .cancelled; save()
        case .running: item.task?.cancel()
        default: break
        }
    }

    public func cancelAll() { items.forEach(cancel) }

    /// Queues a failed or cancelled item again, optionally with a browser's logins.
    public func retry(_ item: DownloadItem, cookiesFrom browser: String? = nil) {
        guard item.canRetry else { return }
        if let browser { item.options.cookiesFromBrowser = browser }
        item.reset()
        // The details may have failed for the same reason (a login) as the download.
        if item.info == nil { item.infoError = nil }
        save()
        start()
        fetchInfo()
    }

    public func remove(_ item: DownloadItem) {
        cancel(item)
        items.removeAll { $0.id == item.id }
        save()
    }

    public func clearFinished() {
        items.removeAll { $0.state == .done }
        save()
    }

    /// For quitting: saves the queue with running downloads as queued, so they
    /// resume on the next launch, then stops them without saving again.
    public func stopForQuit() {
        save()
        stopped = true
        items.filter { $0.state == .running }.forEach { $0.task?.cancel() }
    }

    /// Returns once nothing is queued or running, and no details are being fetched.
    public func waitUntilIdle() async {
        while let runner { await runner.value; if self.runner == nil { break } }
        while let worker = infoWorkers.values.first { await worker.value }
    }

    private func start() {
        guard runner == nil, !stopped, !isHeld else { return }
        runner = Task {
            while !stopped, !isHeld, let item = items.first(where: { $0.state == .queued }) {
                await run(item)
            }
            runner = nil
        }
    }

    /// Starts workers up to infoConcurrency; each takes the next link without
    /// details until there are none left.
    private func fetchInfo() {
        guard fetchesInfo, !stopped else { return }
        while infoWorkers.count < Self.infoConcurrency, items.contains(where: \.needsInfo) {
            let id = UUID()
            infoWorkers[id] = Task {
                while !stopped, let item = items.first(where: \.needsInfo) {
                    await fetchInfo(for: item)
                }
                infoWorkers[id] = nil
            }
        }
    }

    private func fetchInfo(for item: DownloadItem) async {
        item.isFetchingInfo = true
        defer { item.isFetchingInfo = false }
        do {
            let downloader = try makeDownloader()
            let info = try await Task.detached { [url = item.url, options = item.options] in
                try await downloader.info(url, options: options)
            }.value
            item.info = info
            save()
        } catch let error as VDLError {
            item.infoError = error
        } catch {
            item.infoError = .failed(error.localizedDescription)
        }
    }

    private func run(_ item: DownloadItem) async {
        item.state = .running
        openLog(for: item)
        defer { item.logWriter = nil }
        item.record("— \(item.url)")
        let downloader: Downloader
        do { downloader = try makeDownloader() } catch {
            item.state = .failed(error.localizedDescription)
            item.record("— failed: \(error.localizedDescription)")
            save()
            return
        }
        // Events come from yt-dlp's reader threads. Funnel them through a stream
        // and apply them here, in order, all before the final state is set.
        let (events, sink) = AsyncStream.makeStream(of: Downloader.Event.self)
        let task = Task.detached { [url = item.url, options = item.options, directory = item.directory] in
            defer { sink.finish() }
            return try await downloader.download(url, options: options, to: directory) { sink.yield($0) }
        }
        item.task = task
        for await event in events { item.apply(event) }
        do {
            let result = try await task.value
            item.files = result.files
            item.transcripts = result.transcripts
            item.subtitles = result.subtitles
            if item.displayTitle == nil, let file = item.output { item.title = Self.title(fromFileName: file) }
            for file in item.files + item.subtitles + item.transcripts { item.record("— saved \(file.path)") }
            item.state = .done
        } catch is CancellationError {
            item.record("— cancelled")
            item.state = .cancelled
        } catch VDLError.needsLogin(let message) {
            item.record("— needs a login: \(message)")
            item.state = .needsLogin(message)
        } catch {
            item.record("— failed: \(error.localizedDescription)")
            item.state = .failed(error.localizedDescription)
        }
        item.activity = nil
        item.task = nil
        save()
    }

    /// A new log file per run, named by when it started and the video's ID.
    private func openLog(for item: DownloadItem) {
        guard let logDirectory else { return }
        let id = item.info?.id ?? Sites.videoID(from: item.url) ?? String(item.id.uuidString.prefix(8))
        do {
            let writer = try LogFile(directory: logDirectory, videoID: id)
            item.logWriter = writer
            item.logFile = writer.url
            writer.write("# VDL " + Date.ISO8601FormatStyle(timeZone: .current).format(Date()))
        } catch {
            NSLog("vdl: couldn't open a log file in \(logDirectory.path): \(error)")
        }
    }

    /// "Blood_and_Black_Lace_1964 [1JRm5tBNJCg].mp4" -> "Blood and Black Lace 1964"
    static func title(fromFileName url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        if url.pathExtension == "txt" || url.pathExtension == "srt" {
            name = (name as NSString).deletingPathExtension  // the ".en" language tag
        }
        name = name.replacing(/\ \[[^\]]+\]$/, with: "")
        return name.replacingOccurrences(of: "_", with: " ")
    }

    // MARK: Saving between launches

    struct Record: Codable {
        var id: UUID
        var url: String
        var options: DownloadOptions
        var directory: String
        var state: String
        var message: String?
        var title: String?
        var files: [String]
        var transcripts: [String]
        // Added later: optional so older saved queues still load.
        var subtitles: [String]?
        var info: VideoInfo?
        var logFile: String?
    }

    func save() {
        guard let storeURL, !stopped else { return }
        let records = items.map { item -> Record in
            let (state, message): (String, String?) = switch item.state {
            case .queued, .running: ("queued", nil)  // a download in progress resumes next launch
            case .done: ("done", nil)
            case .needsLogin(let m): ("needsLogin", m)
            case .failed(let m): ("failed", m)
            case .cancelled: ("cancelled", nil)
            }
            return Record(id: item.id, url: item.url, options: item.options, directory: item.directory.path,
                          state: state, message: message, title: item.title,
                          files: item.files.map(\.path), transcripts: item.transcripts.map(\.path),
                          subtitles: item.subtitles.map(\.path), info: item.info, logFile: item.logFile?.path)
        }
        do {
            try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: storeURL, options: .atomic)
        } catch {
            NSLog("vdl: couldn't save the queue: \(error)")
        }
    }

    private func load() {
        guard let storeURL, let data = try? Data(contentsOf: storeURL),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return }
        items = records.map { r in
            let item = DownloadItem(id: r.id, url: r.url, options: r.options, directory: URL(fileURLWithPath: r.directory))
            item.state = switch r.state {
            case "done": .done
            case "needsLogin": .needsLogin(r.message ?? "")
            case "failed": .failed(r.message ?? "")
            case "cancelled": .cancelled
            default: .queued
            }
            item.title = r.title
            item.files = r.files.map { URL(fileURLWithPath: $0) }
            item.transcripts = r.transcripts.map { URL(fileURLWithPath: $0) }
            item.subtitles = (r.subtitles ?? []).map { URL(fileURLWithPath: $0) }
            item.info = r.info
            item.logFile = r.logFile.map { URL(fileURLWithPath: $0) }
            return item
        }
        start()
        fetchInfo()
    }
}
