import Foundation

/// Links files: one URL per line, the same format bin/vdl reads with -b.
public enum BatchFile {
    public struct Entry: Equatable, Sendable {
        public var url: String
        /// 1-based line number in the file, for marking it done later.
        public var line: Int
    }

    /// Blank lines and lines starting with # are skipped. A "#" only starts a
    /// trailing comment when whitespace precedes it: URLs carry "#" in
    /// fragments (vimeo.com/123#t=30s), so "url#frag" must survive intact.
    public static func parse(_ text: String) -> [Entry] {
        // components(separatedBy:) rather than split: Swift treats "\r\n" as a
        // single Character, which would hide the line breaks of Windows files.
        var entries: [Entry] = []
        for (i, raw) in text.components(separatedBy: "\n").enumerated() {
            var line = raw
            if let comment = line.firstMatch(of: /\s#/) { line = String(line[..<comment.range.lowerBound]) }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            entries.append(Entry(url: line, line: i + 1))
        }
        return entries
    }

    public static func donePrefix(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "# done \(f.string(from: date)): "
    }

    /// `text` with `line` commented out as done, or nil if that line no longer
    /// holds `url` (the file was edited while a long batch ran).
    public static func markingDone(_ text: String, line: Int, url: String, date: Date = Date()) -> String? {
        var lines = text.components(separatedBy: "\n")
        guard line >= 1, line <= lines.count, lines[line - 1].contains(url) else { return nil }
        lines[line - 1] = donePrefix(date) + lines[line - 1]
        return lines.joined(separator: "\n")
    }

    /// Comment out a finished URL in its file. Returns false if the line no
    /// longer matches. Writes in place (not atomically) so the file keeps its
    /// permissions, like bin/vdl's awk + cat.
    @discardableResult
    public static func markDone(at file: URL, line: Int, url: String, date: Date = Date()) throws -> Bool {
        let text = try String(contentsOf: file, encoding: .utf8)
        guard let marked = markingDone(text, line: line, url: url, date: date) else { return false }
        try Data(marked.utf8).write(to: file)
        return true
    }
}
