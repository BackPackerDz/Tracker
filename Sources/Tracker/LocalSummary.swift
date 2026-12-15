import Foundation
import TrackerCore
#if canImport(FoundationModels) && compiler(>=6.2)
import FoundationModels
#endif

/// The model only sees aggregate numbers. No user text, app names, domains or project names.
struct LocalSummary {
    let report: Productivity
    let period: Period

    var facts: String {
        let minutes = { (seconds: TimeInterval) in Int(seconds / 60) }
        return """
        Période \(period == .day ? "journée" : "semaine").
        Durée active \(minutes(report.active)) min.
        Concentration \(minutes(report.focused)) min dont \(minutes(report.deepWork)) min de travail profond.
        Séquences longues \(report.sessions.count). Interruptions \(report.interruptions).
        Distractions \(minutes(report.distracted)) min.
        """
    }

    var fallback: String {
        let active = Fmt.duration(report.active)
        let deep = Fmt.duration(report.deepWork)
        let start = "Sur \(active) d’activité, \(deep) de travail profond et \(Fmt.duration(report.distracted)) de distractions."
        if let best = report.sessions.max(by: { $0.seconds < $1.seconds }) {
            return start + " La plus longue séquence a duré \(Fmt.duration(best.seconds)), dès \(Fmt.clock(best.start, weekday: period == .week))."
        }
        return start + " Aucune séquence de concentration n’a encore atteint 15 minutes."
    }

    static var available: Bool {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    func generate() async throws -> String? {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26.0, *), Self.available {
            let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: """
                Réponds en français, en deux phrases courtes, sans titre ni Markdown.
                Fais un bilan factuel du temps observé puis donne une suggestion concrète et bienveillante.
                Ne déduis ni métier, ni état personnel, ni comparaison avec d’autres périodes.
                Utilise uniquement les durées fournies. Le travail profond est inclus dans la concentration.
                """)
            let response = try await session.respond(to: facts, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 180))
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        return nil
    }
}
