import Foundation

public enum Transcript {
    /// Readable plain text from an .srt or .vtt file: drops headers, cue numbers,
    /// timings and inline tags, then repeated lines (auto-captions repeat each
    /// line as it scrolls). A port of bin/vdl's sed | awk pipeline.
    public static func plainText(fromSubtitles subtitles: String) -> String {
        var seen = Set<String>()
        var out: [String] = []
        var lines = subtitles.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        for var line in lines {
            if line.hasPrefix("WEBVTT") || line.contains(/^(Kind|Language|NOTE):/)
                || line.wholeMatch(of: /[0-9]+/) != nil || line.contains("-->") { continue }
            line = line.replacing(/<[^>]*>/, with: "")
            if line.allSatisfy({ $0 == " " || $0 == "\t" || $0 == "\r" }) { continue }
            if seen.insert(line).inserted { out.append(line) }
        }
        return out.isEmpty ? "" : out.joined(separator: "\n") + "\n"
    }

    /// Move the subtitle files yt-dlp wrote to `stage` into `directory`, writing
    /// a plain-text transcript next to each. Only `stage` is scanned, so
    /// subtitle files already in `directory` from earlier runs are never touched.
    /// Returns the .txt files.
    public static func finish(stage: URL, into directory: URL) throws -> [URL] {
        let fm = FileManager.default
        let names = try fm.contentsOfDirectory(atPath: stage.path)
        let subs = names.filter { $0.hasSuffix(".srt") }.sorted() + names.filter { $0.hasSuffix(".vtt") }.sorted()
        var written: [URL] = []
        for name in subs {
            let source = stage.appendingPathComponent(name)
            let target = directory.appendingPathComponent(name)
            let txt = directory.appendingPathComponent((name as NSString).deletingPathExtension + ".txt")
            let text = try String(contentsOf: source, encoding: .utf8)
            try Data(plainText(fromSubtitles: text).utf8).write(to: txt)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: source, to: target)
            written.append(txt)
        }
        return written
    }
}
