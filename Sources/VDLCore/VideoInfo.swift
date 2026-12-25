import Foundation

/// What `yt-dlp -J` says about a link, trimmed to what the app shows. Codable
/// so the queue can keep it between launches.
public struct VideoInfo: Codable, Equatable, Sendable {
    public struct Format: Codable, Equatable, Sendable {
        public var id: String
        public var height: Int?
        /// nil when there's no such stream or the site doesn't say.
        public var vcodec: String?
        public var acodec: String?
        public var hasVideo: Bool
        public var hasAudio: Bool
        /// Exact or approximate size in bytes.
        public var size: Int64?
    }

    public var id: String?
    public var title: String?
    public var uploader: String?
    /// Seconds.
    public var duration: Double?
    public var thumbnail: URL?
    /// Video heights on offer, highest first.
    public var heights: [Int]
    /// Languages of subtitles the uploader provided (not automatic captions).
    public var subtitles: [String]
    /// YouTube's automatic English captions exist (transcript mode uses them).
    public var autoCaptions: Bool
    public var isLive: Bool
    /// Set when the link is a playlist rather than one video.
    public var playlistCount: Int?
    public var formats: [Format]

    /// English subtitle tracks the downloads will pick up. They ask for
    /// "en,en-orig", and yt-dlp matches each as a whole language code, so an
    /// uploaded "en-US" or "en-GB" track is not included.
    public var englishSubtitles: [String] { subtitles.filter { $0 == "en" || $0 == "en-orig" } }
    /// English tracks under a regional code ("en-US", "en-GB") that the downloads miss.
    public var otherEnglishSubtitles: [String] { subtitles.filter { $0.hasPrefix("en-") && $0 != "en-orig" } }

    public init(id: String? = nil, title: String? = nil, uploader: String? = nil, duration: Double? = nil,
                thumbnail: URL? = nil, heights: [Int] = [], subtitles: [String] = [], autoCaptions: Bool = false,
                isLive: Bool = false, playlistCount: Int? = nil, formats: [Format] = []) {
        self.id = id
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnail = thumbnail
        self.heights = heights
        self.subtitles = subtitles
        self.autoCaptions = autoCaptions
        self.isLive = isLive
        self.playlistCount = playlistCount
        self.formats = formats
    }

    /// Parses yt-dlp's -J output.
    public init(json: Data) throws {
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        let formats = (raw.formats ?? []).map { f -> Format in
            let v = f.vcodec == "none" ? nil : f.vcodec
            let a = f.acodec == "none" ? nil : f.acodec
            // Some sites (HLS lists) give no codecs at all: then a height means
            // a combined stream, and no height means audio.
            let unknown = f.vcodec == nil && f.acodec == nil
            return Format(id: f.format_id ?? "", height: f.height, vcodec: v, acodec: a,
                          hasVideo: v != nil || (unknown && f.height != nil),
                          hasAudio: a != nil || unknown,
                          size: f.filesize ?? f.filesize_approx)
        }
        self.init(
            id: raw.id,
            title: raw.title,
            uploader: raw.uploader ?? raw.channel,
            duration: raw.duration,
            thumbnail: Self.pickThumbnail(raw),
            heights: Set(formats.filter(\.hasVideo).compactMap(\.height)).sorted(by: >),
            subtitles: (raw.subtitles ?? [:]).keys.filter { $0 != "live_chat" }.sorted(),
            autoCaptions: raw.automatic_captions?.keys.contains { $0 == "en" || $0 == "en-orig" } ?? false,
            isLive: raw.live_status == "is_live" || raw.is_live == true,
            playlistCount: raw._type == "playlist" ? (raw.playlist_count ?? raw.entries?.count ?? 0) : nil,
            formats: formats)
    }

    /// The smallest thumbnail at least 320 wide (a row shows it small, and
    /// YouTube's default is the 1280-wide maxres), else the default.
    private static func pickThumbnail(_ raw: Raw) -> URL? {
        let sized = (raw.thumbnails ?? []).filter { ($0.width ?? 0) >= 320 && $0.url != nil }
        if let best = sized.min(by: { ($0.width ?? 0) < ($1.width ?? 0) }), let url = best.url {
            return URL(string: url)
        }
        return raw.thumbnail.flatMap(URL.init(string:)) ?? raw.thumbnails?.last?.url.flatMap(URL.init(string:))
    }

    /// The formats a video download should end up with: one with video, plus
    /// audio unless it already has some.
    public struct Pick: Equatable, Sendable {
        public var video: Format
        public var audio: Format?
    }

    /// What the format selector should pick, following its branches in order
    /// (see YtDlpArguments.formatSelector): the best video at or under the
    /// height cap plus the best audio, h264 and AAC first if editable. nil for
    /// audio and transcripts, a custom -f, or no usable formats. yt-dlp ranks
    /// formats by more than height, so this is close rather than exact.
    public func pick(_ o: DownloadOptions) -> Pick? {
        guard o.mode == .video, o.formatOverride == nil else { return nil }
        let fits = { (f: Format) in o.maxHeight.map { cap in (f.height ?? 0) <= cap } ?? true }
        let videoOnly = formats.filter { $0.hasVideo && !$0.hasAudio && fits($0) }
        let combined = formats.filter { $0.hasVideo && $0.hasAudio && fits($0) }
        let audioOnly = formats.filter { $0.hasAudio && !$0.hasVideo }
        let h264 = { (f: Format) in f.vcodec?.hasPrefix("avc1") == true }
        let aac = { (f: Format) in f.acodec?.hasPrefix("mp4a") == true }
        func merged(_ v: [Format], _ a: [Format]) -> Pick? {
            guard let video = Self.best(v), let audio = Self.best(a) else { return nil }
            return Pick(video: video, audio: audio)
        }
        func single(_ c: [Format]) -> Pick? { Self.best(c).map { Pick(video: $0, audio: nil) } }
        if o.editable, let p = merged(videoOnly.filter(h264), audioOnly.filter(aac))
            ?? merged(videoOnly.filter(h264), audioOnly) ?? single(combined.filter(h264)) {
            return p
        }
        return merged(videoOnly, audioOnly) ?? single(combined)
    }

    /// A rough size for a download with these options, or nil if the site
    /// doesn't give sizes.
    public func estimatedSize(_ o: DownloadOptions) -> Int64? {
        switch o.mode {
        case .transcript:
            return nil
        case .audio:
            // Re-encoded to mp3 at -V0, roughly 245 kbit/s.
            return duration.map { Int64($0 * 245_000 / 8) }
        case .video:
            guard let p = pick(o), let video = p.video.size else { return nil }
            guard let audio = p.audio else { return video }
            return audio.size.map { video + $0 }
        }
    }

    /// "H.264" for "avc1.640028", "AV1" for "av01.0.08M.08"; nil if unknown.
    public static func codecName(_ vcodec: String?) -> String? {
        guard let c = vcodec?.lowercased(), !c.isEmpty else { return nil }
        let names = [("avc", "H.264"), ("h264", "H.264"), ("hvc1", "H.265"), ("hev1", "H.265"), ("hevc", "H.265"),
                     ("h265", "H.265"), ("vp09", "VP9"), ("vp9", "VP9"), ("vp8", "VP8"), ("av01", "AV1"), ("av1", "AV1")]
        return names.first { c.hasPrefix($0.0) }?.1 ?? String(c.split(separator: ".")[0])
    }

    /// The details line under a queued link's title, e.g.
    /// "TED · 19:18 · up to 2160p · 1080p in H.264 · English subtitles · ~128 MB",
    /// and warnings to show beside it.
    public func summary(for o: DownloadOptions) -> (text: String, warnings: [String]) {
        var parts: [String] = [], warnings: [String] = []
        if let count = playlistCount { parts.append("Playlist of \(count)") }
        if let uploader { parts.append(uploader) }
        if isLive {
            parts.append("Live")
        } else if let d = duration, d > 0 {
            parts.append(Self.durationText(d))
        }
        switch o.mode {
        case .video:
            if let top = heights.first {
                parts.append("up to \(top)p")
                // Say when the download gets less than the best on offer:
                // a height cap, or Editing-friendly (YouTube's H.264 stops at 1080p).
                if let p = pick(o) {
                    let codec = Self.codecName(p.video.vcodec)
                    if let h = p.video.height, h < top {
                        parts.append(o.editable && codec == "H.264" ? "\(h)p in H.264" : "\(h)p")
                    }
                    if o.editable, let codec, codec != "H.264" { warnings.append("no H.264: gets \(codec)") }
                }
            }
            if !englishSubtitles.isEmpty {
                parts.append("English subtitles")
            } else if let other = otherEnglishSubtitles.first {
                warnings.append("subtitles are \(other), which aren't downloaded")
            } else if o.saveSRT, playlistCount == nil {
                warnings.append("no English subtitles")
            }
        case .transcript:
            if englishSubtitles.isEmpty && !autoCaptions {
                warnings.append("no English subtitles or captions")
            } else {
                parts.append(englishSubtitles.isEmpty ? "automatic captions" : "English subtitles")
            }
        case .audio:
            break
        }
        if let size = estimatedSize(o) { parts.append("~" + Self.sizeText(size)) }
        return (parts.joined(separator: " · "), warnings)
    }

    /// "19:18", "1:02:03"
    public static func durationText(_ seconds: Double) -> String {
        let f = DateComponentsFormatter()
        f.allowedUnits = seconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.zeroFormattingBehavior = .pad
        return f.string(from: seconds) ?? ""
    }

    /// "128.1 MB"
    public static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// The tallest; among equals, the last listed (yt-dlp's order is worst to best).
    private static func best(_ formats: [Format]) -> Format? {
        formats.enumerated().max { a, b in
            let (ha, hb) = (a.element.height ?? 0, b.element.height ?? 0)
            return ha != hb ? ha < hb : a.offset < b.offset
        }?.element
    }

    // yt-dlp's field names.
    private struct Raw: Decodable {
        struct Format: Decodable {
            var format_id: String?
            var height: Int?
            var vcodec: String?
            var acodec: String?
            var filesize: Int64?
            var filesize_approx: Int64?
        }
        struct Thumbnail: Decodable {
            var url: String?
            var width: Int?
        }
        var _type: String?
        var id: String?
        var title: String?
        var uploader: String?
        var channel: String?
        var duration: Double?
        var thumbnail: String?
        var thumbnails: [Thumbnail]?
        var formats: [Format]?
        var subtitles: [String: Ignored]?
        var automatic_captions: [String: Ignored]?
        var live_status: String?
        var is_live: Bool?
        var playlist_count: Int?
        var entries: [Ignored]?
    }

    /// Any JSON value, skipped.
    private struct Ignored: Decodable {
        init(from decoder: Decoder) throws {}
    }
}
