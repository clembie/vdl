import Foundation

/// Site-specific rules. Each is a port of the matching part of bin/vdl; keep the two in step.
public enum Sites {
    public static func isYouTube(_ url: String) -> Bool {
        url.contains("youtube.com") || url.contains("youtu.be")
    }

    /// YouTube gates media URLs per "player client"; which one works varies by
    /// video and changes over time. Try the good ones in order rather than
    /// failing at the first 403. Non-YouTube sites ignore the client argument,
    /// so they get a single attempt with none (nil).
    public static func playerClients(for url: String) -> [String?] {
        isYouTube(url) ? ["default,mweb", "mweb", "tv_simply", "web_embedded", "android"] : [nil]
    }

    /// A password-protected Vimeo link only resolves through the player
    /// endpoint -- the plain vimeo.com/ID form dies at an OAuth check before the
    /// password is ever used. Rewrite it so the password actually works.
    public static func vimeoPlayerURL(_ url: String) -> String {
        guard let match = url.firstMatch(of: /^https?:\/\/(www\.)?vimeo\.com\/([0-9]+)/) else { return url }
        return "https://player.vimeo.com/video/\(match.2)"
    }

    /// Only errors that another player client can plausibly fix are worth
    /// retrying: a 403 on the media URL, or a client that doesn't offer the
    /// requested format (-e asks for h264, which some clients don't list). A
    /// dead link, a private video or a full disk fails the same way under every
    /// client, so stop at once. Same patterns as CLIENT_ERRORS in bin/vdl.
    public static func isPlayerClientError(_ stderr: String) -> Bool {
        stderr.contains(/HTTP Error 403|Requested format is not available/)
    }

    /// Errors that mean the site wants a logged-in user: age gates, private and
    /// members-only videos, YouTube's bot check. yt-dlp's own hint for all of
    /// these is "Use --cookies-from-browser or --cookies", so match that too.
    /// Same patterns as LOGIN_ERRORS in bin/vdl.
    public static func isLoginError(_ stderr: String) -> Bool {
        stderr.contains(/Sign in to confirm|--cookies-from-browser|Private video|members-only|Join this channel/)
    }

    /// The video's ID from its link, for naming log files before the details
    /// arrive: YouTube's watch?v=, youtu.be/, shorts/ and live/ forms, and
    /// Vimeo's numeric IDs. nil for anything else.
    public static func videoID(from url: String) -> String? {
        if isYouTube(url), let m = url.firstMatch(of: /[?&]v=([A-Za-z0-9_-]+)/) ?? url.firstMatch(of: /youtu\.be\/([A-Za-z0-9_-]+)/)
            ?? url.firstMatch(of: /youtube\.com\/(?:shorts|live|embed)\/([A-Za-z0-9_-]+)/) {
            return String(m.1)
        }
        if let m = url.firstMatch(of: /vimeo\.com\/(?:video\/)?([0-9]+)/) { return String(m.1) }
        return nil
    }

    /// The last "ERROR: ..." line of yt-dlp's stderr, or its last non-empty line.
    public static func errorSummary(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: \.isNewline).map(String.init)
        return lines.last { $0.hasPrefix("ERROR:") }
            ?? lines.last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            ?? "yt-dlp failed"
    }
}
