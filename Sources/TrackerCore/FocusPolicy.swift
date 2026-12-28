import Foundation

public struct FocusPolicy {
    private var exceptions: [String: Date] = [:]

    public init() {}

    public static func hostname(_ input: String, allowLocal: Bool = false) -> String? {
        let host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard host.count <= 253, allowLocal || host.contains("."),
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                  label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return host
    }

    public mutating func allow(_ domain: String, at now: Date) {
        exceptions[domain.lowercased()] = now.addingTimeInterval(300)
    }

    public func shouldCover(_ activity: Activity, at now: Date, domains: Set<String>,
                            overrides: [String: ActivityCategory]) -> Bool {
        let host = activity.domain.lowercased()
        guard !host.isEmpty, (exceptions[host] ?? .distantPast) <= now else { return false }
        if domains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return true }
        return ActivityCategory.detect(activity, overrides: overrides).kind == .distraction
    }
}
