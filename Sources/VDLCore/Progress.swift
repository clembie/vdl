import Foundation

/// One progress line from yt-dlp, printed by `YtDlpArguments.progressTemplate`.
/// A video download is usually two of these streams in turn (video, then audio),
/// each with its own `formatID` and byte counts.
public struct DownloadProgress: Equatable, Sendable {
    public var status: String
    public var downloadedBytes: Double?
    public var totalBytes: Double?
    /// Bytes per second.
    public var speed: Double?
    /// Seconds remaining.
    public var eta: Double?
    public var formatID: String?
    public var title: String?

    /// 0...1 for the current stream, when the size is known or estimated.
    public var fraction: Double? {
        guard let done = downloadedBytes, let total = totalBytes, total > 0 else { return nil }
        return min(max(done / total, 0), 1)
    }

    public init(status: String, downloadedBytes: Double? = nil, totalBytes: Double? = nil,
                speed: Double? = nil, eta: Double? = nil, formatID: String? = nil, title: String? = nil) {
        self.status = status
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.speed = speed
        self.eta = eta
        self.formatID = formatID
        self.title = title
    }

    /// Fields are status|downloaded|total|total_estimate|speed|eta|format_id|title;
    /// yt-dlp prints "NA" for unknown ones. The title comes last because it may
    /// itself contain "|".
    public init?(line: String) {
        guard line.hasPrefix(YtDlpArguments.progressTag) else { return nil }
        let f = line.dropFirst(YtDlpArguments.progressTag.count)
            .split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard f.count >= 7 else { return nil }
        func num(_ s: String) -> Double? { s == "NA" ? nil : Double(s) }
        func text(_ s: String) -> String? { s == "NA" || s.isEmpty ? nil : s }
        self.init(status: f[0], downloadedBytes: num(f[1]), totalBytes: num(f[2]) ?? num(f[3]),
                  speed: num(f[4]), eta: num(f[5]), formatID: text(f[6]),
                  title: f.count > 7 ? text(f[7...].joined(separator: "|")) : nil)
    }
}
