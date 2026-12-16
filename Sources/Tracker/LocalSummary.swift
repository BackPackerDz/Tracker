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

    var fallback: String {
        let active = Fmt.duration(report.active)
        let deep = Fmt.duration(report.deepWork)
        let start = "You were active for \(active), with \(deep) of deep work and \(Fmt.duration(report.distracted)) of distractions."
        if let best = report.sessions.max(by: { $0.seconds < $1.seconds }) {
            return start + " Your longest focus session lasted \(Fmt.duration(best.seconds)) and started at \(Fmt.clock(best.start, weekday: period == .week))."
        }
        return start + " No focus session has reached 15 minutes yet."
    }

    func generate() async throws -> String? {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26.0, *), LocalIntelligence.available {
            let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
                Respond in English in two short sentences without headings or Markdown.
                Summarize the facts and give one specific, kind suggestion.
                Do not infer a job, personal state or comparisons to other periods.
                Use only the durations supplied. Deep work is part of focus time.
                """)
            let response = try await session.respond(to: facts, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 180))
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        return nil
    }
}
