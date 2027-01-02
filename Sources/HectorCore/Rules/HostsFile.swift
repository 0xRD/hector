import Foundation

/// Reads and rewrites the Netbite section of `/etc/hosts`, leaving every other line untouched.
///
/// The section holds the personal domains first, then, after `listsMarker`, the domains of the
/// subscribed hosts lists. One section keeps flush and uninstall unchanged; the comment line keeps
/// the two parts apart for whoever reads the file.
public enum HostsFile {
    public static let beginMarker = "# >>> netbite managed block: do not edit >>>"
    public static let endMarker = "# <<< netbite managed block <<<"
    public static let listsMarker = "# hosts lists"

    /// `existing` with the Netbite section replaced by `domains` then `listDomains` (removed when
    /// both are empty). `listDomains` is expected sorted and without the personal domains.
    ///
    /// Works on bytes: the rest of the file belongs to the user and may be in any encoding, so it
    /// is copied as it is and never decoded.
    public static func render(existing: Data, domains: [String], listDomains: [String] = []) -> Data {
        var result = existing
        if let section = sectionRange(in: result) { result.removeSubrange(section) }
        let newline = UInt8(ascii: "\n")
        while result.last == newline { result.removeLast() }

        if !domains.isEmpty || !listDomains.isEmpty {
            var lines: [String] = []
            lines.reserveCapacity(2 * (domains.count + listDomains.count) + 3)
            lines.append(beginMarker)
            for domain in domains.sorted() {
                lines.append("0.0.0.0 \(domain)")
                lines.append(":: \(domain)")
            }
            if !listDomains.isEmpty {
                lines.append(listsMarker)
                for domain in listDomains {
                    lines.append("0.0.0.0 \(domain)")
                    lines.append(":: \(domain)")
                }
            }
            lines.append(endMarker)
            if !result.isEmpty { result.append(contentsOf: [newline, newline]) }
            result.append(Data(lines.joined(separator: "\n").utf8))
        }
        result.append(newline)
        return result
    }

    public static func render(existing: String, domains: [String], listDomains: [String] = []) -> String {
        String(decoding: render(existing: Data(existing.utf8), domains: domains, listDomains: listDomains), as: UTF8.self)
    }

    /// The current contents of a hosts file. Empty when there is none; any other failure throws,
    /// so a file that could not be read is never taken for an empty one and written over.
    public static func read(_ url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Data()
        }
    }

    /// The Netbite section with the line break after it. When an end marker is missing, the
    /// section starts at the last begin marker before the end one: what stands between an orphan
    /// marker and the real section is the user's.
    private static func sectionRange(in data: Data) -> Range<Data.Index>? {
        guard var begin = line(beginMarker, in: data, from: data.startIndex),
              let end = line(endMarker, in: data, from: begin.upperBound) else { return nil }
        while let next = line(beginMarker, in: data, from: begin.upperBound), next.lowerBound < end.lowerBound { begin = next }
        return begin.lowerBound..<(end.upperBound < data.endIndex ? end.upperBound + 1 : end.upperBound)
    }

    /// The first line that is exactly `text`, without its line break.
    private static func line(_ text: String, in data: Data, from start: Data.Index) -> Range<Data.Index>? {
        let newline = UInt8(ascii: "\n")
        let needle = Data(text.utf8)
        var start = start
        while let found = data.range(of: needle, in: start..<data.endIndex) {
            if found.lowerBound == data.startIndex || data[found.lowerBound - 1] == newline,
               found.upperBound == data.endIndex || data[found.upperBound] == newline { return found }
            start = found.upperBound
        }
        return nil
    }

    /// Host names currently in the Netbite section, lists included.
    public static func managedDomains(in contents: String) -> [String] {
        let lines = contents.components(separatedBy: "\n")
        guard let begin = lines.firstIndex(of: beginMarker),
              let end = lines[begin...].firstIndex(of: endMarker) else { return [] }
        let hosts = lines[(begin + 1)..<end].compactMap { line -> String? in
            guard !line.hasPrefix("#") else { return nil }
            return line.split(separator: " ", maxSplits: 1).last.map(String.init)
        }
        return Array(Set(hosts)).sorted()
    }
}
