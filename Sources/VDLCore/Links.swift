import Foundation

/// Finds links in pasted or dropped text: a links file, a list, or prose.
public enum Links {
    /// Lines are read with the batch-file rules (skip "#" lines, drop trailing
    /// " # ..." comments), then every http(s) link in what's left is taken, so a
    /// sentence or a list of "Title - URL" lines works too. A bare
    /// "youtu.be/x" or "www.site.com/x" gets https:// added. Duplicates are
    /// dropped, keeping the first.
    public static func extract(from text: String) -> [String] {
        var found: [String] = []
        for entry in BatchFile.parse(text) {
            for token in entry.url.split(whereSeparator: \.isWhitespace).map(String.init) {
                guard let url = normalize(token), !found.contains(url) else { continue }
                found.append(url)
            }
        }
        return found
    }

    static func normalize(_ token: String) -> String? {
        var s = Substring(token)
        // Pasted prose wraps links in <>, () or quotes, and ends sentences after them.
        while let c = s.first, "<(\"'".contains(c) { s = s.dropFirst() }
        while let c = s.last, ".,;:!?'\">".contains(c) || (c == ")" && !s.contains("(")) { s = s.dropLast() }
        let url = String(s)
        if url.contains(/^https?:\/\/[^\/\s]+\.[^\/\s]+/) { return url }
        if url.contains(/^(www\.)?[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}\/\S*$/) { return "https://" + url }
        return nil
    }
}
