import Foundation

public enum LinearIssue {
    private static let pattern = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9])([A-Za-z][A-Za-z0-9]{0,15}-[1-9][0-9]{0,9})(?![A-Za-z0-9])"#)

    public static func fromURL(_ text: String, team: String = "") -> String? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/")
        if host == "linear.app", parts.count >= 3, parts[1] == "issue" {
            let candidate = String(parts[2]).uppercased()
            guard candidate == firstID(in: candidate) else { return nil }
            return candidate
        }
        guard !team.isEmpty, host == "github.com", parts.count >= 4, ["tree","blob"].contains(parts[2]) else { return nil }
        // The final component of a blob is a file. A default branch followed
        // by a ticket-looking folder or filename is not a ticket branch.
        let ref = parts[3]
        guard !["main", "master", "trunk", "develop"].contains(ref.lowercased()) else { return nil }
        guard parts[2] != "blob" || parts.count > 4 else { return nil }
        let branch = parts.dropFirst(3).dropLast(parts[2] == "blob" ? 1 : 0)
        return firstID(in: branch.prefix(2).joined(separator: "/"), team: team)
    }

    public static func firstID(in text: String, team: String = "") -> String? {
        let key = team.uppercased()
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let ids = Set(matches.compactMap { match -> String? in
            guard let range = Range(match.range(at: 1), in: text) else { return nil }
            let id = text[range].uppercased()
            return key.isEmpty || id.hasPrefix(key + "-") ? id : nil
        })
        return ids.count == 1 ? ids.first : nil
    }

    public static func totals(_ blocks: [Block]) -> [(id: String, seconds: TimeInterval)] {
        var times: [String: TimeInterval] = [:]
        for b in blocks {
            if let id = b.activity.issueID { times[id, default: 0] += b.seconds }
        }
        return times.map { (id: $0.key, seconds: $0.value) }.sorted {
            $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds
        }
    }
}
