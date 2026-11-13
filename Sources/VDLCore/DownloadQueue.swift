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

    public internal(set) var title: String?
    public internal(set) var progress: DownloadProgress?
    /// Streams downloaded so far (a video is usually video, then audio).
    public internal(set) var part = 0
    /// What's happening besides plain progress: "Retrying…", "Finishing…".
    public internal(set) var activity: String?
    public internal(set) var files: [URL] = []
    public internal(set) var transcripts: [URL] = []
    /// yt-dlp's output for this item, most recent attempt last; capped.
    public internal(set) var log: [String] = []

    @ObservationIgnored var task: Task<Downloader.Result, Error>?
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

    func reset() {
        state = .queued
        progress = nil
        part = 0
        activity = nil
        formatIDs = []
    }

    func apply(_ event: Downloader.Event) {
        guard state == .running else { return }  // a late event after cancel or finish
        switch event {
        case .attempt(let client):
            log.append(client.map { "— trying player client \($0)" } ?? "— starting")
        case .retrying(let client):
            activity = "Player client \(client) was refused; trying the next one…"
        case .progress(let p):
            progress = p
            if title == nil { title = p.title }
            if let id = p.formatID, !formatIDs.contains(id) { formatIDs.append(id) }
            part = formatIDs.count
            activity = p.status == "finished" ? "Finishing…" : nil
        case .output(_, let line):
            log.append(line)
            if log.count > 500 { log.removeFirst(log.count - 500) }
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
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var stopped = false

    /// `storeURL`: where the queue is saved between launches (nil: not saved).
    /// `makeDownloader` is called per item, so a changed tool setting applies
    /// to the next download.
    public init(storeURL: URL? = nil,
                makeDownloader: @escaping @MainActor () throws -> Downloader = { try Downloader.located() }) {
        self.storeURL = storeURL
        self.makeDownloader = makeDownloader
        load()
    }

    public var hasActiveItems: Bool { items.contains { $0.isActive } }

    /// Adds links that aren't already waiting or downloading. Returns the new items.
    @discardableResult
    public func add(_ urls: [String], options: DownloadOptions, directory: URL) -> [DownloadItem] {
        let new = urls.filter { url in !items.contains { $0.url == url && $0.isActive } }
            .map { DownloadItem(url: $0, options: options, directory: directory) }
        items += new
        save()
        start()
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
        save()
        start()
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

    /// Returns once nothing is queued or running.
    public func waitUntilIdle() async {
        while let runner { await runner.value; if self.runner == nil { break } }
    }

    private func start() {
        guard runner == nil, !stopped else { return }
        runner = Task {
            while !stopped, let item = items.first(where: { $0.state == .queued }) {
                await run(item)
            }
            runner = nil
        }
    }

    private func run(_ item: DownloadItem) async {
        item.state = .running
        item.log.append("— \(item.url)")
        let downloader: Downloader
        do { downloader = try makeDownloader() } catch {
            item.state = .failed(error.localizedDescription)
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
            if item.title == nil, let file = item.output { item.title = Self.title(fromFileName: file) }
            item.state = .done
        } catch is CancellationError {
            item.state = .cancelled
        } catch VDLError.needsLogin(let message) {
            item.state = .needsLogin(message)
        } catch {
            item.state = .failed(error.localizedDescription)
        }
        item.activity = nil
        item.task = nil
        save()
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
                          files: item.files.map(\.path), transcripts: item.transcripts.map(\.path))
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
            return item
        }
        start()
    }
}
