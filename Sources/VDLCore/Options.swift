import Foundation

public enum DownloadMode: String, CaseIterable, Codable, Sendable {
    case video, audio, transcript
}

/// What to download and how. Each property corresponds to one of bin/vdl's flags.
public struct DownloadOptions: Codable, Equatable, Sendable {
    /// -a / -t (video is the default).
    public var mode: DownloadMode = .video
    /// -q: cap on video height, e.g. 1080.
    public var maxHeight: Int?
    /// -e: prefer h264/aac so the file opens in Resolve/Premiere/QuickTime.
    public var editable = false
    /// -f: raw yt-dlp format selector. Replaces the selector built from
    /// maxHeight and editable.
    public var formatOverride: String?
    /// -c: browser to borrow login cookies from (chrome, safari, firefox, brave).
    public var cookiesFromBrowser: String?
    /// -p: download the whole playlist, not just the one video.
    public var wholePlaylist = false
    /// -w: password for a password-protected video (Vimeo).
    public var videoPassword: String?

    public init(mode: DownloadMode = .video, maxHeight: Int? = nil, editable: Bool = false,
                formatOverride: String? = nil, cookiesFromBrowser: String? = nil,
                wholePlaylist: Bool = false, videoPassword: String? = nil) {
        self.mode = mode
        self.maxHeight = maxHeight
        self.editable = editable
        self.formatOverride = formatOverride
        self.cookiesFromBrowser = cookiesFromBrowser
        self.wholePlaylist = wholePlaylist
        self.videoPassword = videoPassword
    }
}

public enum VDLError: Error, Equatable, LocalizedError {
    case toolNotFound(String)
    /// The site wants a signed-in user: age gate, private or members-only video, bot check.
    case needsLogin(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .toolNotFound(let name): return "Couldn't find \(name)."
        case .needsLogin(let message): return message
        case .failed(let message): return message
        }
    }
}
