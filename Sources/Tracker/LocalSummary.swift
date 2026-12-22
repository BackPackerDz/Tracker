import Foundation
import TrackerCore
#if canImport(FoundationModels) && compiler(>=6.2)
import FoundationModels
#endif

/// The summary uses only aggregate numbers. No user text, app names, domains or project names.
struct LocalSummary {
    let report: Productivity
    let period: Period

    var facts: String {
        let minutes = { (seconds: TimeInterval) in Int(seconds / 60) }
        return """
        Period \(period == .day ? "day" : "week").
        Active time \(minutes(report.active)) min.
        Focus \(minutes(report.focused)) min including \(minutes(report.deepWork)) min of deep work.
        Deep work sessions \(report.sessions.count). Interruptions \(report.interruptions).
        Distractions \(minutes(report.distracted)) min.
        """
    }

    /// What stands out, in plain words. The figures around it already give the totals.
    var fallback: String {
        var sentences: [String] = []
        if let best = report.sessions.max(by: { $0.seconds < $1.seconds }) {
            sentences.append("Your longest focus session lasted \(Fmt.duration(best.seconds)), "
                             + (period == .week ? "on \(Fmt.date(best.start, "EEEE")) " : "")
                             + "from \(Fmt.clock(best.start)) to \(Fmt.clock(best.end)).")
        } else { sentences.append("No focus session has reached 15 minutes yet.") }
        if let top = report.totals.max(by: { $0.value < $1.value }), top.value > 0 {
            let name = top.key == .other ? "Uncategorized activity" : top.key.label
            sentences.append("\(name) took \(Fmt.share(top.value, of: report.active)) of your time.")
        }
        return sentences.joined(separator: " ")
    }

    func generate() async throws -> String? {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26.0, *), LocalIntelligence.available {
            let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
                The app already displays all numeric statistics. Respond in English in two short sentences.
                Describe one pattern qualitatively and offer one practical suggestion based on it.
                Do not use numbers, percentages, durations, headings or Markdown.
                Do not infer a job, personal state or comparisons to other periods.
                Distractions are a duration. Deep work is part of focus time.
                """)
            let response = try await session.respond(to: facts, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 180))
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !text.contains(where: \.isNumber) else { return nil }
            return text
        }
        #endif
        return nil
    }
}
