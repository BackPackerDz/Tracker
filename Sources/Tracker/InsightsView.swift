import SwiftUI
import TrackerCore

extension ActivityCategory {
    var label: String {
        switch self {
        case .development: return "Développement"
        case .design: return "Création"
        case .research: return "Recherche"
        case .writing: return "Rédaction"
        case .communication: return "Communication"
        case .meetings: return "Réunions"
        case .career: return "Carrière"
        case .social: return "Réseaux sociaux"
        case .entertainment: return "Divertissement"
        case .other: return "Autre"
        }
    }
}

extension ReminderEngine.Suggestion {
    var message: String {
        self == .rest ? "Vous êtes concentré depuis un moment. Une pause ?"
            : "Vous passez du temps sur une distraction. Revenir à votre tâche ?"
    }
}

struct CategoryPicker: View {
    let model: TrackerModel
    let activity: Activity

    var body: some View {
        let key = ActivityCategory.key(for: activity)
        let automatic = model.inferred[key].map { "IA · " + $0.label }
            ?? "Auto · " + ActivityCategory.detect(activity).label
        Picker("Catégorie", selection: Binding<ActivityCategory?>(
            get: { model.preferences.categories?[key] }, set: { model.categorize(activity, as: $0) }
        )) {
            Text(automatic).tag(ActivityCategory?.none)
            Divider()
            ForEach(ActivityCategory.allCases, id: \.self) { category in
                Text(category.label).tag(Optional(category))
            }
        }.labelsHidden().frame(maxWidth: 200)
            .help("S’applique à tout l’historique de cette source. Le projet reste inchangé.")
    }
}

private enum Tone {
    static let focus = Ink.color(0x347663, 0x94C9AF)
    static let neutral = Ink.color(0x8D9FB9, 0x8298BB)
    static let distraction = Ink.color(0xC36A4E, 0xE8A17D)
    static func fill(_ category: ActivityCategory) -> Color {
        switch category.kind {
        case .focus: return focus
        case .neutral: return neutral
        case .distraction: return distraction
        }
    }
}

struct InsightsView: View {
    let model: TrackerModel
    @State private var explain = false
    @State private var showSummary = false

    var body: some View {
        let report = Productivity(model.blocks, overrides: model.categories)
        let prior = Productivity(model.previousBlocks, overrides: model.categories)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 0) {
                    score(report)
                    Spacer()
                    metric("Temps actif", report.active, prior.active, prior: prior)
                    Spacer()
                    metric("Travail profond", report.deepWork, prior.deepWork, prior: prior)
                    Spacer()
                    metric("Distractions", report.distracted, prior.distracted, prior: prior)
                    Spacer()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Interruptions").foregroundStyle(Ink.secondary)
                        Text(String(report.interruptions)).font(.system(size: 24, weight: .semibold))
                        Text(prior.active > 0 ? "Avant · \(prior.interruptions)" : "Avant · —")
                            .font(.callout).foregroundStyle(Ink.secondary)
                    }
                }.monospacedDigit()
                Divider()
                ActivityChart(model: model)
                HStack {
                    Text(model.period == .day ? "Avant · jour précédent en entier" : "Avant · semaine précédente en entier")
                        .font(.callout).foregroundStyle(Ink.secondary)
                    Spacer()
                    Button { showSummary = true } label: {
                        Label("Voir le bilan", systemImage: "text.alignleft")
                    }.buttonStyle(TrackerButton())
                }
                Divider()
                HStack(alignment: .top, spacing: 24) {
                    categories(report).frame(maxWidth: .infinity)
                    Divider()
                    sessions(report).frame(maxWidth: .infinity)
                }
            }.padding(.trailing, 4).padding(.bottom, 10)
        }
        .sheet(isPresented: $showSummary) {
            SummarySheet(summary: LocalSummary(report: report, period: model.period))
        }
    }

    private func score(_ report: Productivity) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(Ink.track, lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(report.score ?? 0) / 100)
                    .stroke(Tone.focus, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(report.score.map(String.init) ?? "—").font(.system(size: 21, weight: .semibold))
            }.frame(width: 62, height: 62).padding(4)
            VStack(alignment: .leading, spacing: 6) {
                Button { explain.toggle() } label: {
                    Label("Score de focus", systemImage: "info.circle").fontWeight(.medium)
                }.buttonStyle(.plain)
                    .popover(isPresented: $explain) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Calcul du score").font(.headline)
                            Text("Après 15 minutes d’activité, le score sur 100 combine la part du temps concentré (60 %) et celle du travail profond (40 %).")
                            Text("Développement, création, recherche et rédaction comptent comme concentration. Une séquence de 15 minutes ou plus compte comme travail profond. Les écarts de 30 secondes maximum relient les blocs sans ajouter de temps.")
                            Text("Quitter les catégories de concentration après au moins une minute compte comme interruption. Les réseaux sociaux et divertissements comptent comme distractions. Corrigez les catégories dans le journal.")
                        }.frame(width: 340, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(20)
                    }
                Text(report.score == nil ? "Après 15 min" : "Sur 100").foregroundStyle(Ink.secondary)
            }
        }
    }

    private func metric(_ title: String, _ value: TimeInterval, _ old: TimeInterval, prior: Productivity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(Ink.secondary)
            Text(Fmt.duration(value)).font(.system(size: 24, weight: .semibold))
            Text("Avant · " + (prior.active > 0 ? Fmt.duration(old) : "—")).font(.callout).foregroundStyle(Ink.secondary)
        }
    }

    private func categories(_ report: Productivity) -> some View {
        let sorted = report.totals.keys.sorted {
            let a = report.totals[$0] ?? 0, b = report.totals[$1] ?? 0
            return a == b ? $0.rawValue < $1.rawValue : a > b
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Catégories").font(.system(size: 17, weight: .semibold))
            ForEach(sorted, id: \.self) { category in
                let duration = report.totals[category] ?? 0
                HStack(spacing: 10) {
                    Text(category.label).lineLimit(1).frame(width: 128, alignment: .leading)
                    GeometryReader { geo in
                        Capsule().fill(Ink.track).overlay(alignment: .leading) {
                            Capsule().fill(Tone.fill(category)).frame(width: max(2, geo.size.width * duration / max(1, report.active)))
                        }
                    }.frame(height: 7)
                    Text(Fmt.duration(duration)).monospacedDigit().frame(width: 68, alignment: .trailing)
                }
            }
            Text("Modifiez une catégorie dans le journal.").font(.callout).foregroundStyle(Ink.secondary)
        }
    }

    private func sessions(_ report: Productivity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Séquences de travail profond").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(String(report.sessions.count)).foregroundStyle(Ink.secondary)
            }
            if report.sessions.isEmpty {
                Text("Les séquences de 15 minutes de concentration ou plus apparaîtront ici.")
                    .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(report.sessions.reversed(), id: \.start) { run in
                HStack {
                    Circle().fill(Tone.focus).frame(width: 8, height: 8)
                    Text(Fmt.clock(run.start, weekday: model.period == .week) + " – " + Fmt.clock(run.end))
                    Spacer()
                    Text(Fmt.duration(run.seconds)).fontWeight(.semibold)
                }.monospacedDigit()
            }
        }
    }
}

private struct ActivityChart: View {
    let model: TrackerModel

    private struct Bucket: Identifiable {
        let id: Date
        let report: Productivity
    }

    private var buckets: [Bucket] {
        let calendar = Calendar.current
        let unit: Calendar.Component = model.period == .day ? .hour : .day
        var start = model.range.start
        var result = [Bucket]()
        while start < model.range.end, let end = calendar.date(byAdding: unit, value: 1, to: start), end > start {
            let range = DateInterval(start: start, end: end)
            let blocks = model.blocks.compactMap { $0.clipped(to: range) }
            result.append(Bucket(id: start, report: Productivity(blocks, overrides: model.categories)))
            start = end
        }
        return result
    }

    var body: some View {
        let values = buckets
        let peak = max(1, values.map(\.report.active).max() ?? 0)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Text(model.period == .day ? "Activité par heure" : "Activité par jour")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                legend("Concentration", Tone.focus)
                legend("Autre activité", Tone.neutral)
                legend("Distractions", Tone.distraction)
            }
            HStack(spacing: model.period == .day ? 5 : 14) {
                ForEach(values) { bin in
                    let data = bin.report
                    VStack(spacing: 7) {
                        if model.period == .week {
                            Text(Fmt.duration(data.active)).monospacedDigit().font(.callout)
                        }
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle().fill(Tone.distraction).frame(height: 100 * data.distracted / peak)
                            Rectangle().fill(Tone.neutral).frame(height: 100 * max(0, data.active - data.focused - data.distracted) / peak)
                            Rectangle().fill(Tone.focus).frame(height: 100 * data.focused / peak)
                        }.frame(height: 100).background(Ink.rail).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(Fmt.date(bin.id, model.period == .day ? "HH" : "EEE d"))
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(Fmt.duration(data.active)) · Concentration \(Fmt.duration(data.focused)) · Distractions \(Fmt.duration(data.distracted))")
                    .accessibilityElement(children: .combine)
                    .accessibilityValue("Concentration \(Fmt.duration(data.focused)), distractions \(Fmt.duration(data.distracted))")
                }
            }
        }
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(title).font(.callout).foregroundStyle(Ink.secondary)
        }
    }
}

private struct SummarySheet: View {
    @State private var snapshot: LocalSummary
    @State private var result: String?
    @State private var working = false
    @State private var failed = false
    @State private var task: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    init(summary: LocalSummary) { _snapshot = State(initialValue: summary) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(snapshot.period == .day ? "Bilan de la journée" : "Bilan de la semaine")
                .font(.system(size: 23, weight: .semibold, design: .serif))
            Text(snapshot.fallback).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let result {
                Label("Apple Intelligence · à vérifier", systemImage: "sparkles").font(.headline)
                ScrollView { Text(result).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 120)
            } else if working {
                ProgressView("Synthèse sur ce Mac…").controlSize(.small)
            } else if !LocalIntelligence.available {
                Text("La synthèse IA nécessite macOS 26 et Apple Intelligence disponible sur ce Mac.").foregroundStyle(Ink.secondary)
            } else if snapshot.report.active < 60 {
                Text("La synthèse IA sera disponible après une minute d’activité.").foregroundStyle(Ink.secondary)
            } else {
                Text(failed ? "Synthèse indisponible. Le bilan chiffré reste accessible." :
                        "La synthèse utilise uniquement les durées et les compteurs, sans nom d’application ni de projet.")
                    .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Générer une synthèse locale") {
                    working = true
                    task = Task {
                        let text = try? await snapshot.generate()
                        guard !Task.isCancelled else { return }
                        result = text
                        failed = text == nil
                        working = false
                    }
                }.buttonStyle(TrackerButton(filled: true))
            }
            HStack { Spacer(); Button("Terminé") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 510).onDisappear { task?.cancel() }
    }
}
