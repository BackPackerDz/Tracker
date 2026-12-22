import SwiftUI
import TrackerCore

struct TimelineScale {
    let interval: DateInterval
    let step: TimeInterval

    init(blocks: [Block], day: DateInterval) {
        let start = (blocks.first?.start ?? day.start).timeIntervalSince(day.start)
        let end = (blocks.last?.end ?? day.start).timeIntervalSince(day.start)
        let steps: [TimeInterval] = [5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200]
        let step = steps.first { ceil(end / $0) - floor(start / $0) <= 8 } ?? 10800
        let aligned = floor(start / step) * step
        let duration = min(day.duration, max(4 * step, ceil(end / step) * step - aligned))
        // Shift the interval back near midnight so it stays on the selected day.
        let offset = min(aligned, day.duration - duration)
        self.interval = DateInterval(start: day.start + offset, duration: duration)
        self.step = step
    }

    var ticks: [Date] {
        stride(from: 0, through: interval.duration, by: step).map { interval.start + $0 }
    }
}

/// The lanes of a day. Detail follows the available width, so that a day with
/// hundreds of short visits stays as readable as a quiet one.
struct DayTracks {
    enum Lane: String {
        case focus = "Focus\ndepth", projects = "Projects", apps = "Apps", meetings = "Meetings"
        var height: CGFloat {
            switch self {
            case .focus: 60
            case .projects: 26
            case .apps: 28
            case .meetings: 18
            }
        }
    }

    static let ruler: CGFloat = 22
    static let spacing: CGFloat = 9
    private static let pitch: CGFloat = 5

    let scale: TimelineScale
    let lanes: [Lane]
    let width: CGFloat
    let pulses: [Pulse]
    let slice: TimeInterval
    let projects: [Stretch<String>]
    let apps: [Stretch<String>]
    let meetings: [DateInterval]

    init(blocks: [Block], day: DateInterval, lanes: [Lane], width: CGFloat, meetings: [DateInterval] = [],
         categories: CategoryIndex) {
        let scale = TimelineScale(blocks: blocks, day: day)
        let width = max(1, width)
        let point = scale.interval.duration / width
        let count = max(1, Int(width / Self.pitch))
        self.scale = scale
        self.lanes = lanes
        self.width = width
        self.meetings = meetings.compactMap { $0.intersection(with: scale.interval) }.filter { $0.duration > 0 }
        slice = scale.interval.duration / Double(count)
        pulses = Pulse.slices(blocks, in: scale.interval, count: count, categories: categories)
        projects = lanes.contains(.projects)
            ? Stretch.group(blocks, gap: 3 * point, minimum: 10 * point) { $0.activity.project } : []
        // Leave enough room for an icon.
        apps = Stretch.group(blocks, gap: 3 * point, minimum: 26 * point) { $0.activity.source }
    }

    static func height(_ lanes: [Lane]) -> CGFloat {
        lanes.reduce(ruler) { $0 + spacing + $1.height }
    }

    func top(of lane: Lane) -> CGFloat {
        Self.height(lanes.prefix { $0 != lane }) + Self.spacing
    }

    func lane(at y: CGFloat) -> Lane {
        lanes.last { y >= top(of: $0) - Self.spacing / 2 } ?? lanes[0]
    }

    func x(_ date: Date) -> CGFloat {
        width * date.timeIntervalSince(scale.interval.start) / scale.interval.duration
    }

    func date(at x: CGFloat) -> Date {
        scale.interval.start + scale.interval.duration * Double(min(1, max(0, x / width)))
    }

    func frame(_ start: Date, _ end: Date, in lane: Lane) -> CGRect {
        let left = x(start)
        return CGRect(x: left, y: top(of: lane), width: max(2, x(end) - left - 2), height: lane.height)
    }
}

struct DayTimeline: View {
    let model: TrackerModel
    let categories: CategoryIndex
    static let gutter: CGFloat = 62
    static let explanation = "The wave rises while you stay focused and reaches full height after about 15 minutes. It falls when you switch to something else, faster for distractions."

    private var lanes: [DayTracks.Lane] {
        var lanes: [DayTracks.Lane] = [.focus]
        if !model.preferences.projects.isEmpty { lanes.append(.projects) }
        lanes.append(.apps)
        if !model.meetingCalendar.slots.isEmpty { lanes.append(.meetings) }
        return lanes
    }

    var body: some View {
        let lanes = lanes
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: DayTracks.spacing) {
                Color.clear.frame(height: DayTracks.ruler)
                ForEach(lanes, id: \.self) { lane in
                    let name = Text(lane.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.secondary)
                        .frame(height: lane.height).contentShape(Rectangle())
                    if lane == .focus { name.help(Self.explanation) } else { name }
                }
            }.frame(width: Self.gutter, alignment: .leading).accessibilityHidden(true)
            GeometryReader { proxy in
                let tracks = DayTracks(blocks: model.blocks, day: model.range, lanes: lanes, width: proxy.size.width,
                                       meetings: model.meetingCalendar.slots, categories: categories)
                ZStack(alignment: .topLeading) {
                    TrackLanes(model: model, tracks: tracks, categories: categories)
                    TrackProbe(model: model, tracks: tracks)
                }
            }
        }
        .frame(height: DayTracks.height(lanes))
        .padding(.leading, 16).padding(.trailing, 18).padding(.top, 8).padding(.bottom, 14)
        .background(Ink.rail, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .zIndex(1)
    }
}

private struct TrackLanes: View {
    let model: TrackerModel
    let tracks: DayTracks
    let categories: CategoryIndex
    @State private var progress = Ink.still ? 1.0 : 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Blocks to emphasize. An explicit selection wins over the current filter.
    private var emphasis: Set<Int64>? {
        if !model.selection.isEmpty { return Set(model.selection) }
        return model.filter == nil ? nil : Set(model.visible.map(\.id))
    }

    var body: some View {
        let lit = emphasis
        let highlight = lit.map { ids in
            Pulse.slices(model.blocks, in: tracks.scale.interval, count: tracks.pulses.count, categories: categories) { ids.contains($0.id) }
        }
        let colors = Dictionary(uniqueKeysWithValues: Set(tracks.projects.map(\.key)).map { ($0, Ink.project($0, model)) })
        let marks = model.selection.isEmpty ? [] : Stretch.group(
            model.blocks.filter { lit?.contains($0.id) == true },
            gap: 2 * tracks.scale.interval.duration / tracks.width, minimum: 0) { _ in 0 }
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                grid(context, height: size.height)
                for mark in marks {
                    let left = tracks.x(mark.start)
                    let bar = CGRect(x: left, y: DayTracks.ruler - 3, width: max(3, tracks.x(mark.end) - left), height: 3)
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(Ink.accent))
                }
                for stretch in tracks.projects {
                    clip(stretch, color: colors[stretch.key] ?? Ink.empty, in: faded(context, stretch, lit))
                }
                for stretch in tracks.apps { source(stretch, in: faded(context, stretch, lit)) }
                for meeting in tracks.meetings {
                    let frame = tracks.frame(meeting.start, meeting.end, in: .meetings).insetBy(dx: 0.5, dy: 0.5)
                    context.stroke(Path(roundedRect: frame, cornerRadius: 5), with: .color(Ink.tertiary))
                    label("Meeting", in: frame, inset: 8, context)
                }
                playhead(context, height: size.height)
            } symbols: {
                ForEach(icons) { AppGlyph(activity: $0.activity, kind: $0.kind, size: 18).tag($0.id) }
            }
            PulseBars(pulses: tracks.pulses, slice: tracks.slice, highlight: highlight, progress: progress)
                .frame(height: DayTracks.Lane.focus.height)
                .offset(y: tracks.top(of: .focus))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline from \(Fmt.clock(tracks.scale.interval.start)) to \(Fmt.clock(tracks.scale.interval.end)). Use the sessions list to select activity.")
        .onAppear {
            guard progress < 1 else { return }
            if reduceMotion { progress = 1 }
            else { withAnimation(.easeOut(duration: 0.8)) { progress = 1 } }
        }
    }

    private struct Icon: Identifiable {
        let id: String
        let activity: Activity
        let kind: ActivityCategory.Kind
    }

    private var icons: [Icon] {
        var known = Set<String>()
        return tracks.apps.compactMap { stretch in
            guard known.insert(stretch.key).inserted,
                  let activity = stretch.blocks.first(where: { $0.activity.source == stretch.key })?.activity else { return nil }
            return Icon(id: stretch.key, activity: activity, kind: categories[activity].kind)
        }
    }

    private func grid(_ context: GraphicsContext, height: CGFloat) {
        let step = tracks.scale.step
        for tick in tracks.scale.ticks {
            let x = tracks.x(tick)
            context.fill(Path(CGRect(x: min(x, tracks.width - 1), y: DayTracks.ruler, width: 1, height: height - DayTracks.ruler)),
                         with: .color(Ink.line))
            let text = context.resolve(Text(Fmt.clock(tick, seconds: step < 60)).font(.system(size: 11).monospacedDigit())
                .foregroundColor(Ink.tertiary))
            let width = text.measure(in: CGSize(width: 90, height: 20)).width
            context.draw(text, at: CGPoint(x: min(max(x, width / 2), tracks.width - width / 2), y: 7))
        }
    }

    private func playhead(_ context: GraphicsContext, height: CGFloat) {
        let now = Date()
        guard model.isToday, tracks.scale.interval.contains(now) else { return }
        let x = tracks.x(now)
        context.fill(Path(CGRect(x: x - 0.75, y: DayTracks.ruler, width: 1.5, height: height - DayTracks.ruler)), with: .color(Ink.accent))
        context.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: DayTracks.ruler - 3.5, width: 7, height: 7)), with: .color(Ink.accent))
    }

    /// A stretch recedes when most of it is outside the emphasis.
    private func faded(_ context: GraphicsContext, _ stretch: Stretch<String>, _ lit: Set<Int64>?) -> GraphicsContext {
        guard let lit else { return context }
        let seconds = stretch.blocks.reduce(0) { $0 + (lit.contains($1.id) ? $1.seconds : 0) }
        var context = context
        if seconds < stretch.seconds / 2 { context.opacity = 0.28 }
        return context
    }

    private func clip(_ stretch: Stretch<String>, color: Color, in context: GraphicsContext) {
        let frame = tracks.frame(stretch.start, stretch.end, in: .projects)
        let shape = Path(roundedRect: frame, cornerRadius: min(5, frame.width / 2))
        var inside = context
        inside.clip(to: shape)
        if stretch.key.isEmpty {
            var lines = Path()
            for x in stride(from: frame.minX - frame.height, to: frame.maxX, by: 6) {
                lines.move(to: CGPoint(x: x, y: frame.maxY))
                lines.addLine(to: CGPoint(x: x + frame.height, y: frame.minY))
            }
            inside.stroke(lines, with: .color(Ink.empty.opacity(0.6)))
            context.stroke(Path(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), cornerRadius: min(5, frame.width / 2)),
                           with: .color(Ink.empty.opacity(0.7)))
        } else {
            context.fill(shape, with: .color(color.opacity(0.24)))
            inside.fill(Path(CGRect(x: frame.minX, y: frame.minY, width: 3, height: frame.height)), with: .color(color))
            label(stretch.key, in: frame, inset: 10, context)
        }
    }

    private func source(_ stretch: Stretch<String>, in context: GraphicsContext) {
        let frame = tracks.frame(stretch.start, stretch.end, in: .apps)
        context.fill(Path(roundedRect: frame, cornerRadius: min(6, frame.width / 2)), with: .color(Ink.track.opacity(0.75)))
        guard frame.width >= 21, let icon = context.resolveSymbol(id: stretch.key) else { return }
        // The icon already identifies the app, so a shortened name would only add noise.
        let labelled = label(stretch.key, in: frame, inset: 28, shortens: false, context)
        context.draw(icon, at: CGPoint(x: labelled ? frame.minX + 15 : frame.midX, y: frame.midY))
    }

    /// Shortens a name that does not fit, and leaves it out when too little would remain.
    @discardableResult
    private func label(_ name: String, in frame: CGRect, inset: CGFloat, shortens: Bool = true, _ context: GraphicsContext) -> Bool {
        let room = frame.width - inset - 7
        func resolve(_ name: String) -> (text: GraphicsContext.ResolvedText, width: CGFloat) {
            let text = context.resolve(Text(name).font(.system(size: 11, weight: .medium)).foregroundColor(Ink.primary))
            return (text, text.measure(in: CGSize(width: 800, height: 20)).width)
        }
        guard room > 16 else { return false }
        var result = resolve(name)
        if result.width > room {
            var count = min(name.count - 1, Int(CGFloat(name.count) * room / result.width))
            repeat {
                guard shortens, count >= 5 else { return false }
                result = resolve(name.prefix(count).trimmingCharacters(in: .whitespaces) + "…")
                count -= 1
            } while result.width > room
        }
        context.draw(result.text, at: CGPoint(x: frame.minX + inset, y: frame.midY), anchor: .leading)
        return true
    }
}

/// Pointer tracking lives apart from the lanes, so that moving across a crowded day never redraws them.
private struct TrackProbe: View {
    let model: TrackerModel
    let tracks: DayTracks
    @State private var pointer: CGPoint?
    @State private var drag: ClosedRange<CGFloat>?

    private struct Tip {
        var title: String
        var detail: String
        var rows: [(color: Color, name: String, seconds: TimeInterval)] = []
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let drag {
                let band = RoundedRectangle(cornerRadius: 6, style: .continuous)
                band.fill(Ink.accent.opacity(0.14)).overlay(band.strokeBorder(Ink.accent))
                    .frame(width: max(2, drag.upperBound - drag.lowerBound))
                    .offset(x: drag.lowerBound)
                    .padding(.top, DayTracks.ruler - 2)
                card(Tip(title: Fmt.duration(Summary(blocks(in: drag)).active),
                         detail: Fmt.clock(tracks.date(at: drag.lowerBound)) + " – " + Fmt.clock(tracks.date(at: drag.upperBound))),
                     near: CGPoint(x: drag.upperBound, y: tracks.top(of: .focus)))
            } else if let pointer {
                Ink.primary.opacity(0.4).frame(width: 1).padding(.top, DayTracks.ruler)
                    .offset(x: min(tracks.width - 1, max(0, pointer.x)))
                if let tip = tip(at: pointer) { card(tip, near: pointer) }
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): pointer = point
            case .ended: pointer = nil
            }
        }
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard drag != nil || abs(value.translation.width) > 3 else { return }
                let edge = min(tracks.width, max(0, value.location.x))
                drag = min(value.startLocation.x, edge)...max(value.startLocation.x, edge)
            }
            .onEnded { value in
                let extending = NSEvent.modifierFlags.contains(.command)
                if let drag { model.select(blocks(in: drag).map(\.id), extending: extending) }
                else { model.select(stretch(at: value.location)?.blocks.map(\.id) ?? [], extending: extending) }
                drag = nil
            })
        .accessibilityHidden(true)
    }

    private func blocks(in range: ClosedRange<CGFloat>) -> [Block] {
        let start = tracks.date(at: range.lowerBound), end = tracks.date(at: range.upperBound)
        return model.visible.filter { $0.start < end && $0.end > start }
    }

    private func stretch(at point: CGPoint) -> Stretch<String>? {
        let date = tracks.date(at: point.x)
        let lane = tracks.lane(at: point.y)
        let options = lane == .apps || tracks.projects.isEmpty ? tracks.apps : tracks.projects
        return options.first { $0.start <= date && date < $0.end }
    }

    private func tip(at point: CGPoint) -> Tip? {
        let date = tracks.date(at: point.x)
        switch tracks.lane(at: point.y) {
        case .focus:
            let index = min(tracks.pulses.count - 1, Int(point.x / tracks.width * CGFloat(tracks.pulses.count)))
            guard tracks.pulses.indices.contains(index), tracks.pulses[index].active > 0 else { return nil }
            let pulse = tracks.pulses[index]
            let start = tracks.scale.interval.start + Double(index) * tracks.slice
            let rows = [(ActivityCategory.Kind.focus, pulse.focus), (.neutral, pulse.neutral), (.distraction, pulse.distraction)]
            return Tip(title: Fmt.clock(start, seconds: tracks.slice < 60) + " – " + Fmt.clock(start + tracks.slice, seconds: tracks.slice < 60),
                       detail: "Focus depth " + Fmt.share(pulse.depth, of: pulse.active),
                       rows: rows.filter { $0.1 > 0 }.map { ($0.0.color, $0.0.label, $0.1) })
        case .projects:
            guard let stretch = stretch(at: point) else { return nil }
            return Tip(title: Ink.label(stretch.key), detail: span(stretch))
        case .apps:
            guard let stretch = stretch(at: point) else { return nil }
            let sources = SourceTotal.ranked(stretch.blocks)
            return Tip(title: sources.count == 1 ? stretch.key : "\(sources.count) apps and sites", detail: span(stretch),
                       rows: sources.count == 1 ? [] : sources.prefix(4).map { (.clear, $0.id, $0.seconds) })
        case .meetings:
            guard let meeting = tracks.meetings.first(where: { $0.contains(date) }) else { return nil }
            return Tip(title: "Scheduled meeting", detail: Fmt.clock(meeting.start) + " – " + Fmt.clock(meeting.end))
        }
    }

    private func span(_ stretch: Stretch<String>) -> String {
        Fmt.clock(stretch.start) + " – " + Fmt.clock(stretch.end) + "  ·  " + Fmt.duration(stretch.seconds)
    }

    private func card(_ tip: Tip, near point: CGPoint) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let flipped = point.x + 236 > tracks.width
        return VStack(alignment: .leading, spacing: 4) {
            Text(tip.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            Text(tip.detail).font(.system(size: 11)).foregroundStyle(Ink.secondary)
            ForEach(tip.rows, id: \.name) { row in
                HStack(spacing: 6) {
                    if row.color != .clear { RoundedRectangle(cornerRadius: 2).fill(row.color).frame(width: 8, height: 8) }
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 12)
                    Text(Fmt.duration(row.seconds)).foregroundStyle(Ink.secondary)
                }.font(.system(size: 11))
            }
        }
        .monospacedDigit().padding(.horizontal, 11).padding(.vertical, 8)
        .frame(maxWidth: 220, alignment: .leading).fixedSize()
        .background(Ink.paper, in: shape).overlay(shape.strokeBorder(Ink.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .frame(width: 220, alignment: flipped ? .trailing : .leading)
        .offset(x: flipped ? point.x - 234 : point.x + 14, y: max(0, point.y - 14))
        .allowsHitTesting(false)
    }
}

/// One track per day on a shared clock, so that habits line up.
struct WeekTimeline: View {
    let model: TrackerModel
    let categories: CategoryIndex

    private struct Day: Identifiable {
        let id: Date
        let blocks: [Block]
        let range: DateInterval
    }

    var body: some View {
        let dates = (0..<7).map { Calendar.current.date(byAdding: .day, value: $0, to: model.range.start)! }
        let entries = dates.map { Period.day.interval(for: $0) }.map { day in model.blocks.compactMap { $0.clipped(to: day) } }
        // Whole hours from the earliest start to the latest end of the week.
        let first = floor(zip(entries, dates).compactMap { $0.first?.start.timeIntervalSince($1) }.min().map { $0 / 3600 } ?? 9)
        let last = ceil(zip(entries, dates).compactMap { $0.last?.end.timeIntervalSince($1) }.max().map { $0 / 3600 } ?? 18)
        let hours = max(4, last - first)
        let days = zip(entries, dates).map { blocks, date in
            Day(id: date, blocks: blocks, range: DateInterval(start: date + first * 3600, duration: hours * 3600))
        }
        let step = hours <= 8 ? 1.0 : hours <= 16 ? 2 : 4
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Color.clear.frame(width: DayTimeline.gutter)
                GeometryReader { proxy in
                    ForEach(Array(stride(from: 0, through: hours, by: step)), id: \.self) { hour in
                        Text(String(format: "%02d:00", Int(first + hour) % 24)).font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(Ink.tertiary).fixedSize()
                            .position(x: min(max(16, proxy.size.width * hour / hours), proxy.size.width - 16), y: 7)
                    }
                }
                Color.clear.frame(width: 72)
            }.frame(height: 18).padding(.horizontal, 8)
            ForEach(days) { day in
                Button {
                    model.changePeriod(.day)
                    model.navigate(to: day.id)
                } label: {
                    row(day, step: step / hours)
                }
                .buttonStyle(RowButton()).disabled(day.id > Date())
                .accessibilityLabel("\(Fmt.date(day.id, "EEEE")), \(Fmt.duration(Summary(day.blocks).active)) active")
                .help("Open \(Fmt.date(day.id, "EEEE, MMMM d"))")
            }
        }
        .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 8)
        .background(Ink.rail, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ day: Day, step: Double) -> some View {
        let today = Calendar.current.isDateInToday(day.id)
        let matches = { (block: Block) in
            model.filter == nil || (model.byProject ? block.activity.project : block.activity.source) == model.filter
        }
        let active = Summary(day.blocks.filter(matches)).active
        return HStack(spacing: 0) {
            Text(Fmt.date(day.id, "EEE d")).font(.system(size: 12, weight: today ? .semibold : .medium))
                .foregroundStyle(today ? Ink.primary : Ink.secondary).frame(width: DayTimeline.gutter, alignment: .leading)
            GeometryReader { proxy in
                let count = max(1, Int(proxy.size.width / 4))
                let point = day.range.duration / max(1, proxy.size.width)
                let ribbon = model.preferences.projects.isEmpty ? []
                    : Stretch.group(day.blocks, gap: 2 * point, minimum: 4 * point) { $0.activity.project }
                VStack(spacing: 3) {
                    PulseBars(pulses: Pulse.slices(day.blocks, in: day.range, count: count, categories: categories),
                              slice: day.range.duration / Double(count),
                              highlight: model.filter == nil ? nil
                                  : Pulse.slices(day.blocks, in: day.range, count: count, categories: categories, including: matches),
                              thickness: 2.5)
                    if !model.preferences.projects.isEmpty {
                        let colors = ribbon.map { Ink.project($0.key, model) }
                        Canvas { context, size in
                            for (stretch, color) in zip(ribbon, colors) {
                                let left = stretch.start.timeIntervalSince(day.range.start) / point
                                let bar = CGRect(x: left, y: 0, width: max(2, stretch.end.timeIntervalSince(stretch.start) / point - 1), height: 3)
                                var context = context
                                if let filter = model.filter, model.byProject, filter != stretch.key { context.opacity = 0.25 }
                                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(color))
                            }
                        }.frame(height: 3)
                    }
                }
                .background {
                    Canvas { context, size in
                        for fraction in stride(from: 0, through: 1.0001, by: step) {
                            context.fill(Path(CGRect(x: min(size.width - 1, size.width * fraction), y: -5, width: 1, height: size.height + 10)),
                                         with: .color(Ink.line))
                        }
                    }
                }
            }
            Text(active > 0 ? Fmt.duration(active) : "—").font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(active > 0 ? Ink.primary : Ink.tertiary).frame(width: 72, alignment: .trailing)
        }
        .frame(height: 22).padding(.horizontal, 8).padding(.vertical, 4)
    }
}
