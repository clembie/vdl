import AppKit
import SwiftUI
import VDLCore

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            LinkBar(model: model)
            Divider()
            QueueList(model: model, queue: model.queue)
            Divider()
            SettingsPanel(model: model)
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor, lineWidth: 4)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct LinkBar: View {
    @Bindable var model: AppModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                // Vertical so a pasted list keeps its line breaks (and its # comments).
                TextField("Paste or drop links…", text: $model.linkText, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { model.addLinkText(); focused = false }
                Button("Add") { model.addLinkText(); focused = false }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let notice = model.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }
}

struct QueueList: View {
    var model: AppModel
    var queue: DownloadQueue

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Downloads").font(.headline)
                Spacer()
                if queue.items.contains(where: \.canRetry) {
                    Button("Retry Failed") { model.retryFailed() }
                }
                Button("Clear Finished") { queue.clearFinished() }
                    .disabled(!queue.items.contains { $0.state == .done })
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if queue.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle").font(.largeTitle).foregroundStyle(.tertiary)
                    Text("Paste links (⌘V), drop them here, or open a links file (⌘O).")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(queue.items) { item in
                                ItemRow(item: item, model: model)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .id(item.id)
                                Divider().padding(.leading, 118)  // under the text, past the thumbnail
                            }
                        }
                    }
                    // New links go at the bottom; keep them in view.
                    .onChange(of: queue.items.last?.id) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

struct ItemRow: View {
    var item: DownloadItem
    var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Thumbnail(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle ?? displayURL)
                    .lineLimit(1)
                    .truncationMode(.middle)
                details
                HStack(spacing: 6) {
                    if item.displayTitle != nil {
                        Text(displayURL).lineLimit(1).truncationMode(.middle)
                        Text("·")
                    }
                    if item.state == .queued {
                        OptionsMenu(item: item)
                    } else {
                        Text(item.options.summary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                status
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .contentShape(Rectangle())
        .contextMenu { menu }
    }

    private var displayURL: String {
        item.url.replacing(/^https?:\/\/(www\.)?/, with: "")
    }

    /// "Stub Channel · 12:34 · up to 1080p · English subtitles · ~82 MB", or
    /// where the details are at.
    @ViewBuilder private var details: some View {
        Group {
            if let info = item.info {
                let (text, warnings) = info.summary(for: item.options)
                HStack(spacing: 6) {
                    if !text.isEmpty { Text(text) }
                    if !warnings.isEmpty {
                        if !text.isEmpty { Text("·") }
                        Text(warnings.joined(separator: " · ")).foregroundStyle(.orange)
                    }
                }
            } else if item.isFetchingInfo {
                Text("Getting details…")
            } else if case .needsLogin(let message) = item.infoError {
                Text("Details need a login").help(message)
            } else if let error = item.infoError {
                Text("No details: \(error.localizedDescription)").lineLimit(1).help(error.localizedDescription)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .queued:
            Text("Waiting").font(.caption).foregroundStyle(.secondary)
        case .running:
            VStack(alignment: .leading, spacing: 2) {
                if let fraction = item.progress?.fraction, item.activity == nil {
                    ProgressView(value: fraction)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                Text(item.activity ?? progressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .done:
            Text(doneText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        case .needsLogin(let message):
            Label(loginHint, systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .help(message)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
                .textSelection(.enabled)
        case .cancelled:
            Text("Cancelled").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var doneText: String {
        var text = item.output.map { "Saved \($0.lastPathComponent)" } ?? "Done"
        if item.options.saveSRT, item.options.mode == .video {
            text += item.subtitles.isEmpty ? " · no English subtitles to save" : " and its .srt"
        }
        return text
    }

    private var loginHint: String {
        if let used = Browser.named(item.options.cookiesFromBrowser) {
            return "Still needs a login with \(used.displayName)'s cookies. Is \(used.displayName) signed in to the site?"
        }
        return "Needs a login: age-gated, private or members-only."
    }

    /// "62% of 473 MB · 4.1 MB/s · 2 min left · part 2"
    private var progressText: String {
        guard let p = item.progress else { return "Starting…" }
        var parts: [String] = []
        if let f = p.fraction {
            let total = p.totalBytes.map { " of " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
            parts.append("\(Int(f * 100))%\(total)")
        }
        if let speed = p.speed { parts.append(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s") }
        if let eta = p.eta, eta > 0 { parts.append(Self.eta(eta)) }
        if item.part > 1 { parts.append("part \(item.part)") }
        return parts.isEmpty ? "Downloading…" : parts.joined(separator: " · ")
    }

    static func eta(_ seconds: Double) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .short
        f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : seconds >= 60 ? [.minute] : [.second]
        return (f.string(from: seconds) ?? "") + " left"
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 8) {
            if case .needsLogin = item.state {
                retryWithLogin
            }
            if item.isActive {
                iconButton("xmark", help: "Cancel") { model.queue.cancel(item) }
            } else if item.canRetry, !isLoginFailure {
                // A login failure only gets "Retry with…"; a plain retry is in the context menu.
                iconButton("arrow.clockwise", help: "Retry") { model.queue.retry(item) }
            } else if item.state == .done, item.output != nil {
                iconButton("magnifyingglass", help: "Show in Finder") { revealOutput() }
            }
        }
        .padding(.top, 2)
    }

    private var isLoginFailure: Bool {
        if case .needsLogin = item.state { return true }
        return false
    }

    /// "Retry with Brave" when a browser is chosen in the settings (and wasn't
    /// already tried); otherwise a menu of browsers.
    @ViewBuilder private var retryWithLogin: some View {
        let used = Browser.named(item.options.cookiesFromBrowser)
        if model.browser != .none, model.browser != used {
            Button("Retry with \(model.browser.displayName)") {
                model.queue.retry(item, cookiesFrom: model.browser.rawValue)
            }
            .controlSize(.small)
        } else {
            Menu("Retry with…") {
                ForEach(Browser.allCases.filter { $0 != .none }) { browser in
                    Button(browser.displayName) { model.queue.retry(item, cookiesFrom: browser.rawValue) }
                }
            }
            .controlSize(.small)
            .fixedSize()
            .help("Use the logins from a browser where you're signed in to the site")
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .help(help)
    }

    private func revealOutput() {
        let files = item.files + item.subtitles + item.transcripts
        if !files.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(files) }
    }

    @ViewBuilder private var menu: some View {
        Button("Copy Link") { copy(item.url) }
        switch item.state {
        case .failed(let message), .needsLogin(let message):
            Button("Copy Error") { copy(message) }
        default:
            EmptyView()
        }
        Button("Copy Log") { copy(item.log.joined(separator: "\n")) }
            .disabled(item.log.isEmpty)
        if let file = item.logFile, FileManager.default.fileExists(atPath: file.path) {
            Button("Show Log File") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
        if item.output != nil {
            Button("Show in Finder") { revealOutput() }
        }
        Divider()
        if item.canRetry {
            Button("Retry") { model.queue.retry(item) }
        }
        if item.isActive {
            Button("Cancel") { model.queue.cancel(item) }
        }
        Button("Remove from List") { model.queue.remove(item) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Mode and quality for a link that hasn't started yet.
struct OptionsMenu: View {
    var item: DownloadItem

    var body: some View {
        Menu {
            Picker("Download as", selection: binding(\.mode)) {
                ForEach(DownloadMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            if item.options.mode == .video {
                Picker("Quality", selection: Binding(
                    get: { item.options.maxHeight ?? 0 },
                    set: { item.options.maxHeight = $0 == 0 ? nil : $0 })) {
                    Text(label("Best", height: item.info?.heights.first, cap: nil)).tag(0)
                    ForEach(heights, id: \.self) { Text(label("\($0)p", height: nil, cap: $0)).tag($0) }
                }
                Toggle("Editing-friendly (H.264/AAC)", isOn: binding(\.editable))
                Toggle("Keep subtitles as .srt", isOn: binding(\.saveSRT))
            }
        } label: {
            // The borderless style ignores the row's caption font unless it's set here.
            Text(item.options.summary).font(.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// The heights this video has (below its best), or the usual list before
    /// the details arrive. The current cap is always included.
    private var heights: [Int] {
        var list = item.info.map { Array($0.heights.dropFirst().filter { $0 >= 240 }) }
            ?? Quality.allCases.compactMap(\.maxHeight)
        if let cap = item.options.maxHeight, !list.contains(cap) { list.append(cap) }
        return list.sorted(by: >)
    }

    /// "720p  ~60 MB", "Best (1080p)  ~82 MB"
    private func label(_ name: String, height: Int?, cap: Int?) -> String {
        var text = height.map { "\(name) (\($0)p)" } ?? name
        var o = item.options
        o.maxHeight = cap
        if let size = item.info?.estimatedSize(o) { text += "  ~" + VideoInfo.sizeText(size) }
        return text
    }

    private func binding<T>(_ path: WritableKeyPath<DownloadOptions, T>) -> Binding<T> {
        Binding(get: { item.options[keyPath: path] }, set: { item.options[keyPath: path] = $0 })
    }
}

struct SettingsPanel: View {
    @Bindable var model: AppModel

    private let labelWidth: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Download") {
                Picker("Download as", selection: $model.mode) {
                    ForEach(DownloadMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Text("for links you add next").font(.caption).foregroundStyle(.secondary)
            }
            row("Video") {
                Picker("Quality", selection: $model.quality) {
                    ForEach(Quality.allCases) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Toggle("Editing-friendly (H.264/AAC)", isOn: $model.editable)
                    .help("Without this, best quality is often AV1 + Opus, which Resolve, Premiere and QuickTime won't import.")
                Toggle("Keep subtitles as .srt", isOn: $model.saveSRT)
                    .help("English subtitles are embedded in the video either way. This also saves them as an .srt next to it, for editors that import subtitle files. Only subtitles the uploader provided; use Transcript for automatic captions.")
            }
            .disabled(model.mode != .video)
            row("Logins") {
                Picker("Logins from", selection: $model.browser) {
                    ForEach(Browser.allCases) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Text("for age-gated, private and members-only videos")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            row("Save to") {
                Text(model.outputDirectory.path(percentEncoded: false)
                    .replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.head)  // the end of a path is the informative part
                    .foregroundStyle(.secondary)
                    .help(model.outputDirectory.path)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Choose…") { model.chooseOutputDirectory() }
                Button { model.revealOutputDirectory() } label: { Image(systemName: "folder") }
                    .help("Open in Finder")
            }
            row("Tools") { ToolsRow(tools: model.tools) }
        }
        .padding(14)
    }

    /// A labelled settings row whose content stretches to the panel width.
    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label).frame(width: labelWidth, alignment: .trailing)
            HStack(spacing: 8) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Which yt-dlp, deno and ffmpeg are in use, and their updates.
struct ToolsRow: View {
    var tools: ToolsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if tools.isChecking && tools.ytDlp.tool == nil {
                Text("Checking tools…").foregroundStyle(.secondary)
            } else if let problem = tools.problem {
                Text(problem).foregroundStyle(.red).textSelection(.enabled)
            } else {
                Text(([tools.ytDlp.label, tools.deno.label, tools.ffmpeg.label] + [tools.av1].compactMap { $0 })
                    .joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .help(paths)
            }
            if let status = tools.status ?? (tools.inApp ? tools.lastCheckText : nil) {
                Text(status)
                    .foregroundStyle(tools.statusIsError ? .orange : .secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        if tools.inApp {
            Toggle("Update automatically", isOn: Binding(get: { tools.autoUpdate }, set: { tools.autoUpdate = $0 }))
                .help("Check once a day for new versions of yt-dlp and deno, between downloads.")
                .controlSize(.small)
            if tools.isUpdating {
                ProgressView().controlSize(.small)
            } else {
                Button("Check Now") { Task { await tools.checkForUpdates() } }
                    .controlSize(.small)
                    .help("Check for new versions of yt-dlp and deno now")
            }
            Menu {
                Button("Use Built-in Versions") { tools.useBundled() }
                    .disabled(tools.ytDlp.tool?.source != .updated && tools.deno.tool?.source != .updated)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(tools.isUpdating)
        }
        Button { tools.refresh() } label: { Image(systemName: "arrow.clockwise") }
            .buttonStyle(.borderless)
            .help("Check again")
    }

    private var paths: String {
        [tools.ytDlp, tools.deno, tools.ffmpeg].compactMap { $0.tool.map { "\($0.url.path)" } }.joined(separator: "\n")
    }
}

/// The video's thumbnail once the details arrive; the mode's symbol until then.
/// Audio and transcript downloads keep the symbol as a badge.
struct Thumbnail: View {
    var item: DownloadItem

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(.quaternary)
            if let url = item.info?.thumbnail {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        symbol
                    }
                }
            } else {
                symbol
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .bottomTrailing) {
            if item.info?.thumbnail != nil, item.options.mode != .video {
                Image(systemName: item.options.mode.symbol)
                    .font(.caption2)
                    .padding(4)
                    .background(.regularMaterial, in: Circle())
                    .padding(3)
            }
        }
    }

    private var symbol: some View {
        Image(systemName: item.options.mode.symbol).foregroundStyle(.secondary)
    }
}
