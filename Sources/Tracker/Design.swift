import SwiftUI
import TrackerCore

/// Petrol and mint come from the app icon. Contrast and color vision deficiencies
/// were checked on these surfaces, so change the colors as a set.
enum Ink {
    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(value >> 16) / 255,
                           green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, alpha: 1)
        })
    }

    static let paper = color(0xFAFCFC, 0x0D181C)
    static let rail = color(0xEDF3F4, 0x142126)
    static let raised = color(0xE4EBEC, 0x1D2C31)
    static let track = color(0xD5DEE0, 0x2C3C42)
    static let thumb = color(0xFFFFFF, 0x3A4C52)

    static let primary = color(0x0E2128, 0xEAF2F2)
    static let secondary = color(0x4C5E64, 0xA2B1B4)
    static let tertiary = color(0x68797E, 0x79898E)
    static let line = primary.opacity(0.09)

    static let accent = color(0x047062, 0x5BD7B8)
    static let button = color(0x023E40, 0x4CD1B1)
    static let onButton = color(0xFFFFFF, 0x001B19)

    // What the time was, from focused to distracting. Neutral stays gray on purpose.
    static let focus = color(0x01967E, 0x27B798)
    static let neutral = color(0x8DA2AF, 0x607582)
    static let distraction = color(0xE26725, 0xE97A40)

    // Which project it belongs to. Mint and orange are missing because they already mean something.
    static let empty = color(0xB4C1C5, 0x4C5E65)
    static let palette = [color(0x2D7BDB, 0x4893EA), color(0xE2A520, 0xC8900F), color(0xDF5E96, 0xE35A96),
                          color(0x7651D3, 0x9780E7), color(0x61A02D, 0x67A831), color(0x30ABCE, 0x239ABC),
                          color(0xD93A45, 0xDF4A56), color(0x903D8B, 0xA748A6)]

    @MainActor static func project(_ name: String, _ model: TrackerModel) -> Color {
        if name.isEmpty { return empty }
        let hash = name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0x7fffffff }
        return palette[(model.preferences.projects.firstIndex(of: name) ?? hash) % palette.count]
    }
    static func label(_ value: String) -> String { value.isEmpty ? "Unassigned" : value }

    /// Offscreen renders cannot sample glass or wait for motion.
    @MainActor static var still = false
}

enum Fmt {
    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds == 0 { return interval > 0 ? "< 1 s" : "0 min" }
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        return String(format: "%dh %02dm", seconds / 3600, (seconds / 60) % 60)
    }
    /// The same value with each number apart from its unit.
    static func parts(_ interval: TimeInterval) -> [(value: String, unit: String)] {
        let seconds = max(0, Int(interval))
        if seconds < 60 { return [(String(seconds), seconds == 0 ? "min" : "s")] }
        if seconds < 3600 { return [(String(seconds / 60), "min")] }
        return [(String(seconds / 3600), "h"), (String(format: "%02d", (seconds / 60) % 60), "m")]
    }
    /// Whole hours read better in a sentence.
    static func goal(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60)h" : duration(Double(minutes * 60))
    }
    static func share(_ part: TimeInterval, of whole: TimeInterval) -> String {
        guard whole > 0 else { return "0%" }
        let percent = 100 * part / whole
        return percent > 0 && percent < 1 ? "< 1%" : "\(Int(percent.rounded()))%"
    }
    static func date(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = format
        return f.string(from: date)
    }
    static func clock(_ date: Date, seconds: Bool = false, weekday: Bool = false) -> String {
        self.date(date, (weekday ? "EEE " : "") + (seconds ? "HH:mm:ss" : "HH:mm"))
    }
    static func span(_ b: Block) -> String {
        let start = clock(b.start, seconds: b.seconds < 60)
        let end = clock(b.end, seconds: b.seconds < 60)
        return start == end ? start : start + " – " + end
    }
    @MainActor static func heading(_ model: TrackerModel) -> (title: String, detail: String) {
        let range = model.range
        let calendar = Calendar.current
        if model.period == .day {
            let detail = date(model.day, "MMMM d, yyyy")
            if calendar.isDateInToday(model.day) { return ("Today", date(model.day, "EEEE, ") + detail) }
            if calendar.isDateInYesterday(model.day) { return ("Yesterday", date(model.day, "EEEE, ") + detail) }
            return (date(model.day, "EEEE"), detail)
        }
        let last = range.end - 1
        let sameMonth = calendar.isDate(range.start, equalTo: last, toGranularity: .month)
        let detail = date(range.start, "MMMM d") + " – " + date(last, sameMonth ? "d, yyyy" : "MMMM d, yyyy")
        let current = Period.week.interval(for: Date()).start
        if range.start == current { return ("This week", detail) }
        return (range.end == current ? "Last week" : "Week \(date(range.start, "w"))", detail)
    }
}

extension ActivityCategory.Kind {
    var color: Color {
        switch self {
        case .focus: Ink.focus
        case .neutral: Ink.neutral
        case .distraction: Ink.distraction
        }
    }
    var label: String {
        switch self {
        case .focus: "Focus"
        case .neutral: "Other activity"
        case .distraction: "Distractions"
        }
    }
}

extension ActivityCategory {
    var label: String {
        switch self {
        case .planning: "Planning"
        case .development: "Development"
        case .design: "Design"
        case .research: "Research"
        case .writing: "Writing"
        case .communication: "Communication"
        case .meetings: "Meetings"
        case .career: "Career"
        case .social: "Social media"
        case .entertainment: "Entertainment"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .planning: "checklist"
        case .development: "chevron.left.forwardslash.chevron.right"
        case .design: "paintbrush.pointed"
        case .research: "books.vertical"
        case .writing: "pencil.line"
        case .communication: "bubble.left.and.bubble.right"
        case .meetings: "video"
        case .career: "briefcase"
        case .social: "person.2"
        case .entertainment: "play.rectangle"
        case .other: "square.dashed"
        }
    }
}

// MARK: - Controls

struct TrackerButton: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, filled: filled) }

    private struct Face: View {
        let configuration: Configuration
        let filled: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            configuration.label.font(.system(size: 13, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 30)
                .foregroundStyle(filled ? Ink.onButton : Ink.primary)
                .background(filled ? Ink.button : Ink.raised, in: shape)
                .overlay(shape.fill(Ink.primary.opacity(hovering && enabled ? 0.08 : 0)))
                .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// A square symbol that shows its edges on hover. Always pair it with help and an accessibility label.
struct IconButton: ButtonStyle {
    var size: CGFloat = 28
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, size: size) }

    private struct Face: View {
        let configuration: Configuration
        let size: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label.labelStyle(.iconOnly).font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(hovering && enabled ? Ink.primary : Ink.secondary)
                .frame(width: size, height: size)
                .background(Ink.primary.opacity(hovering && enabled ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

struct RowButton: ButtonStyle {
    var selected = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected) }

    private struct Face: View {
        let configuration: Configuration
        let selected: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(selected ? Ink.accent.opacity(0.13) : Ink.primary.opacity(hovering ? 0.045 : 0),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

struct Segments<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    @Namespace private var space

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.value) { option in
                let chosen = option.value == selection
                Button { withAnimation(.snappy(duration: 0.2)) { selection = option.value } } label: {
                    Text(option.label).font(.system(size: 12, weight: .medium)).fixedSize()
                        .foregroundStyle(chosen ? Ink.primary : Ink.secondary)
                        .padding(.horizontal, 11).frame(height: 22)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Ink.thumb)
                                    .shadow(color: .black.opacity(0.13), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "thumb", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(3).background(Ink.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

extension View {
    /// A bar that floats above content. Glass on macOS 26, a solid surface elsewhere.
    @ViewBuilder func floatingSurface(cornerRadius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !Ink.still {
            glassEffect(.regular.tint(Ink.rail.opacity(0.72)), in: shape)
        } else { solidSurface(shape) }
        #else
        solidSurface(shape)
        #endif
    }

    private func solidSurface(_ shape: RoundedRectangle) -> some View {
        background { shape.fill(Ink.rail).shadow(color: .black.opacity(0.22), radius: 18, y: 8) }
            .overlay(shape.strokeBorder(Ink.primary.opacity(0.12)))
    }

    func sectionTitle() -> some View {
        font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.primary).accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Icons

@MainActor
enum IconStore {
    private static var cache: [String: NSImage?] = [:]

    static func app(_ bundle: String) -> NSImage? {
        guard !bundle.isEmpty else { return nil }
        if let known = cache[bundle] { return known }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[bundle] = .some(image)
        return image
    }
}

/// The real icon for an app. Sites get a lettered tile instead of the browser's icon,
/// because fetching a favicon would tell a server what was visited.
struct AppGlyph: View {
    let activity: Activity
    var kind = ActivityCategory.Kind.neutral
    var size: CGFloat = 20

    var body: some View {
        Group {
            if activity.domain.isEmpty, let icon = IconStore.app(activity.bundle) {
                // System icons include a margin that lettered tiles do not have.
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: size * 1.18, height: size * 1.18)
            } else {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(kind.color.opacity(0.2))
                    .frame(width: size, height: size)
                    .overlay {
                        Text(Self.letter(activity)).font(.system(size: size * 0.56, weight: .bold, design: .rounded))
                            .foregroundStyle(Ink.primary.opacity(0.85))
                    }
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }

    static func letter(_ activity: Activity) -> String {
        let name = activity.source.hasPrefix("www.") ? String(activity.source.dropFirst(4)) : activity.source
        return name.first(where: { $0.isLetter || $0.isNumber }).map { $0.uppercased() } ?? "?"
    }
}

/// The five bars of the app icon.
struct BrandMark: View {
    var height: CGFloat = 16
    var color: Color = Ink.accent
    static let bars: [CGFloat] = [0.35, 0.67, 1, 0.65, 0.38]

    var body: some View {
        HStack(spacing: height * 0.1) {
            ForEach(Self.bars.indices, id: \.self) { index in
                Capsule().fill(color.opacity(1 - Double(index) * 0.1))
                    .frame(width: height * 0.15, height: height * Self.bars[index])
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}

// MARK: - Figures

/// Numbers carry the value, so units step back.
struct DurationText: View {
    let seconds: TimeInterval
    var size: CGFloat = 20

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
            ForEach(Array(Fmt.parts(seconds).enumerated()), id: \.offset) { _, part in
                HStack(alignment: .firstTextBaseline, spacing: size * 0.05) {
                    Text(part.value).font(.system(size: size, weight: .semibold)).tracking(size * -0.025)
                        .contentTransition(.numericText())
                    Text(part.unit).font(.system(size: max(10, size * 0.5), weight: .medium)).foregroundStyle(Ink.secondary)
                }
            }
        }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(Fmt.duration(seconds))
    }
}

/// What a color stands for. Used wherever a waveform or a chart needs a legend.
struct KindLabel: View {
    let kind: ActivityCategory.Kind
    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2.5).fill(kind.color).frame(width: 9, height: 9)
            Text(kind == .neutral ? "Other" : kind.label)
        }.font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
    }
}

struct KindFigure: View {
    let kind: ActivityCategory.Kind
    let seconds: TimeInterval
    /// Adds the share of this total below the value.
    var total: TimeInterval?
    var size: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            KindLabel(kind: kind)
            DurationText(seconds: seconds, size: size)
            if let total { Text(Fmt.share(seconds, of: total)).font(.system(size: 12)).foregroundStyle(Ink.secondary) }
        }.fixedSize().accessibilityElement(children: .combine)
    }
}

/// A value next to the longest one in its list. Only the end that carries the value is rounded.
struct ShareBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            UnevenRoundedRectangle(bottomTrailingRadius: height * 0.4, topTrailingRadius: height * 0.4).fill(color)
                .frame(width: max(2, proxy.size.width * fraction))
        }.frame(height: height).accessibilityHidden(true)
    }
}

struct ScoreRing: View {
    let score: Int?
    var size: CGFloat = 60

    var body: some View {
        ZStack {
            Circle().stroke(Ink.track, lineWidth: size * 0.085)
            Circle().trim(from: 0, to: CGFloat(score ?? 0) / 100)
                .stroke(Ink.focus, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: size * -0.01) {
                Text(score.map(String.init) ?? "—").font(.system(size: size * 0.34, weight: .semibold)).tracking(-0.3)
                Text("Score").font(.system(size: max(9, size * 0.115), weight: .medium)).foregroundStyle(Ink.secondary)
            }
        }
        .padding(size * 0.05).frame(width: size, height: size)
        .accessibilityElement(children: .ignore).accessibilityLabel("Focus score")
        .accessibilityValue(score.map { "\($0) out of 100" } ?? "Available after 15 active minutes")
    }
}

/// How a stretch of time splits between focus, other activity and distractions.
struct KindBar: View {
    let focus: TimeInterval
    let neutral: TimeInterval
    let distraction: TimeInterval
    var height: CGFloat = 4

    init(_ report: Productivity, height: CGFloat = 4) {
        focus = report.focused
        distraction = report.distracted
        neutral = report.other
        self.height = height
    }

    var body: some View {
        Canvas { context, size in
            let parts = [(focus, Ink.focus), (neutral, Ink.neutral), (distraction, Ink.distraction)].filter { $0.0 > 0 }
            let total = parts.reduce(0) { $0 + $1.0 }
            guard total > 0 else { return }
            let room = size.width - 2 * CGFloat(parts.count - 1)
            var x: CGFloat = 0
            context.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2))
            for (value, color) in parts {
                let width = room * value / total
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(color))
                x += width + 2
            }
        }
        .frame(height: height).accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus \(Fmt.duration(focus)), other \(Fmt.duration(neutral)), distractions \(Fmt.duration(distraction))")
    }
}

/// One tick for each quarter hour of the daily goal. Focused time lights up first,
/// so the mark between two ticks shows when the focus goal is reached.
struct GoalMeter: View {
    let report: Productivity
    let goal: Int
    let focusGoal: Int
    var height: CGFloat = 14

    init(report: Productivity, preferences: Preferences, height: CGFloat = 14) {
        self.report = report
        goal = preferences.activeGoal
        focusGoal = preferences.focusGoal
        self.height = height
    }

    private var minutes: Int { goal > 720 ? 30 : 15 }
    /// The mark stands out because it is taller than the ticks.
    private static let overhang: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            let step = Double(minutes * 60)
            let count = max(1, Int((Double(goal * 60) / step).rounded()))
            let thickness = min(4, size.width / CGFloat(count) * 0.5)
            let pitch = count > 1 ? (size.width - thickness) / CGFloat(count - 1) : size.width
            if focusGoal < goal {
                let x = CGFloat(focusGoal) / CGFloat(minutes) * pitch - (pitch - thickness) / 2
                context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Ink.secondary))
            }
            for index in 0..<count {
                let tick = CGRect(x: CGFloat(index) * pitch, y: Self.overhang, width: thickness, height: size.height - 2 * Self.overhang)
                let path = Path(roundedRect: tick, cornerRadius: thickness / 2)
                context.fill(path, with: .color(Ink.track))
                let middle = (Double(index) + 0.5) * step
                if report.focused >= middle { context.fill(path, with: .color(Ink.focus)) }
                else if report.active >= middle { context.fill(path, with: .color(Ink.neutral)) }
            }
        }
        .frame(height: height + 2 * Self.overhang).padding(.vertical, -Self.overhang)
        .accessibilityElement(children: .ignore).accessibilityLabel("Daily goal")
        .accessibilityValue("\(Fmt.share(report.active, of: Double(goal * 60))) of \(Fmt.goal(goal)), focus \(Fmt.share(report.focused, of: Double(focusGoal * 60))) of \(Fmt.goal(focusGoal))")
        .help("Each tick is \(minutes) minutes of your \(Fmt.goal(goal)) goal. Focused time comes first, and the mark is your \(Fmt.goal(focusGoal)) focus goal.")
    }
}

/// The day as a waveform. A bar grows with focus depth and its color says what the
/// time was spent on. Focus sits at the core, distractions at the tips.
struct PulseBars: View, Animatable {
    let pulses: [Pulse]
    /// Seconds in a slice. A bar is full when all of them are deep.
    let slice: TimeInterval
    /// Draw these in full color and let the rest recede.
    var highlight: [Pulse]?
    var thickness: CGFloat = 3
    var progress: Double = 1
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard !pulses.isEmpty, slice > 0 else { return }
            var recede = context
            if highlight != nil { recede.opacity = 0.22 }
            draw(pulses, in: recede, size: size, silence: true)
            if let highlight { draw(highlight, in: context, size: size, silence: false) }
        }.accessibilityHidden(true)
    }

    private func draw(_ pulses: [Pulse], in context: GraphicsContext, size: CGSize, silence: Bool) {
        let pitch = size.width / CGFloat(pulses.count)
        let thickness = min(thickness, pitch * 0.7)
        for (index, pulse) in pulses.enumerated() {
            let x = CGFloat(index) * pitch + (pitch - thickness) / 2
            // Shallow time keeps a visible height, so depth never hides activity.
            let level = min(1, (0.26 * pulse.active + 0.74 * pulse.depth) / slice) * growth(index, of: pulses.count)
            func bar(_ seconds: TimeInterval, _ color: Color) {
                let height = max(thickness, size.height * level * seconds / pulse.active)
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: thickness, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: thickness / 2), with: .color(color))
            }
            guard pulse.active > 0 else {
                if silence {
                    let dot = CGRect(x: x + thickness / 2 - 1, y: size.height / 2 - 1, width: 2, height: 2)
                    context.fill(Path(ellipseIn: dot), with: .color(Ink.track))
                }
                continue
            }
            if pulse.distraction > 0 { bar(pulse.active, Ink.distraction) }
            if pulse.neutral > 0 { bar(pulse.focus + pulse.neutral, Ink.neutral) }
            if pulse.focus > 0 { bar(pulse.focus, Ink.focus) }
        }
    }

    /// Bars rise from left to right.
    private func growth(_ index: Int, of count: Int) -> CGFloat {
        CGFloat(min(1, max(0, progress * 1.6 - 0.6 * Double(index) / Double(max(1, count)))))
    }
}
