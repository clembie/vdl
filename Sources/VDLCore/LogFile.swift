import Foundation

/// One download's yt-dlp output, written as it arrives, for reading after the
/// fact: the in-app log is capped and gone once the item is removed.
final class LogFile {
    let url: URL
    private let handle: FileHandle

    /// "<directory>/20261225-115420-QtqM8g6kbTo.log". Appends if the file
    /// exists (a retry within the same second).
    init(directory: URL, videoID: String, date: Date = Date()) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeID = videoID.replacing(/[^A-Za-z0-9_-]/, with: "_")
        url = directory.appendingPathComponent("\(Self.stamp.string(from: date))-\(safeID).log")
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
    }

    deinit { try? handle.close() }

    func write(_ line: String) {
        try? handle.write(contentsOf: Data((line + "\n").utf8))
    }

    /// Deletes logs older than `age`, so the folder doesn't grow forever.
    static func prune(_ directory: URL, olderThan age: TimeInterval, now: Date = Date()) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasSuffix(".log") {
            let file = directory.appendingPathComponent(name)
            if let modified = (try? fm.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
               now.timeIntervalSince(modified) > age {
                try? fm.removeItem(at: file)
            }
        }
    }

    static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()
}
