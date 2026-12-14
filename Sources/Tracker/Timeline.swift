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

struct DayTimeline: View {
    let model: TrackerModel
    @State private var pointer: CGFloat?
    @State private var dragIDs: [Int64] = []

    var body: some View {
        let entries = model.blocks
        let scale = TimelineScale(blocks: entries, day: model.range)
        let time = scale.interval
        let selection = model.selected
        let selectedIDs = Set(dragIDs.isEmpty ? model.selection : dragIDs)
        let keys = entries.map { Ink.key($0,model) }
        let filter = model.filter
        let colors = entries.map { Ink.group(Ink.key($0, model), model: model) }
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let x = { (d: Date) in width * d.timeIntervalSince(time.start) / time.duration }
            let hit = { (location: CGFloat) -> Block? in
                let point = time.start.addingTimeInterval(Double(location / max(1,width)) * time.duration)
                return entries.last { $0.start <= point && point < $0.end }
            }
            let hovered = selectedIDs.isEmpty ? pointer.flatMap(hit) : nil
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let area = CGRect(x: 0, y: 10, width: width, height: 53)
                    context.fill(Path(roundedRect: area, cornerRadius: 6), with: .color(Ink.rail))
                    for k in stride(from: 0, through: Int(width) - 10, by: 7) {
                        var dash = Path()
                        dash.move(to: CGPoint(x: k, y: 59))
                        dash.addLine(to: CGPoint(x: min(k + 23, Int(width) - 1), y: 14))
                        context.stroke(dash, with: .color(Ink.empty.opacity(0.16)), lineWidth: 1)
                    }
                    for (i,b) in entries.enumerated() {
                        let chosen = selectedIDs.isEmpty ? (hovered ?? selection)?.id == b.id : selectedIDs.contains(b.id)
                        let w = x(b.end) - x(b.start)
                        let box = CGRect(x: x(b.start), y: chosen ? 4 : 10, width: max(1, w - min(2, w * 0.10)),
                                         height: chosen ? 65 : 53)
                        let dim = (!selectedIDs.isEmpty && !chosen) || (filter != nil && keys[i] != filter)
                        let path = Path(roundedRect: box, cornerRadius: min(8, w/4))
                        context.fill(path, with: .color(colors[i].opacity(dim && !chosen ? 0.19 : 1)))
                        if w > 66, !dim || chosen {
                            let text = Text(Ink.label(keys[i])).font(.system(size: 12, weight: .medium))
                                .foregroundColor(Color(red: 0.065,green: 0.075,blue: 0.07))
                            let size = context.resolve(text).measure(in: CGSize(width: 700,height: 20))
                            if size.width + 14 < box.width {
                                context.draw(text, at: CGPoint(x: box.midX,y: box.midY))
                            }
                        }
                        if chosen, box.width > 10 {
                            context.fill(Path(ellipseIn: CGRect(x: box.midX-3,y: 56,width: 6,height: 6)), with: .color(.white))
                        }
                    }
                }.frame(height: 74)
                ForEach(scale.ticks, id: \.self) { date in
                    let inset: CGFloat = scale.step < 60 ? 28 : 18
                    Text(Fmt.clock(date, seconds: scale.step < 60))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.secondary)
                        .position(x: min(max(inset, x(date)), width - inset), y: 85)
                }
                if let pointer, let b = hovered {
                    Text("\(Fmt.span(b))   ·   \(b.activity.source)   ·   \(Fmt.duration(b.seconds))")
                        .lineLimit(1).font(.callout.weight(.medium)).padding(.horizontal,10).padding(.vertical,6)
                        .background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                        .frame(width: 330)
                        .position(x: min(max(165,pointer),width-165), y: 36)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: 98)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase { case .active(let point): pointer = point.x; case .ended: pointer = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = min(value.startLocation.x, value.location.x)
                    let end = max(value.startLocation.x, value.location.x)
                    if end - start > 3 {
                        dragIDs = entries.filter { x($0.start) < end && x($0.end) > start }.map(\.id)
                    }
                }
                .onEnded { value in
                    model.filter = nil
                    if let id = dragIDs.first {
                        model.selectedID = id
                        if dragIDs.count > 1 { model.selection = dragIDs }
                    } else if let b = hit(value.location.x) {
                        model.selectedID = b.id
                    } else { model.selection = [] }
                    dragIDs = []
                    pointer = nil
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Frise de la journée, \(entries.count) activités. Sélection disponible dans le journal.")
        }.frame(height: 98)
    }
}

struct WeekTimeline: View {
    let model: TrackerModel

    var body: some View {
        let dates = (0..<7).map { Calendar.current.date(byAdding: .day, value: $0, to: model.range.start)! }
        let days = dates.map { date in
            model.blocks.compactMap { $0.clipped(to: Period.day.interval(for: date)) }
        }
        let totals = days.map { Summary($0).active }
        let peak = max(1, totals.max() ?? 0)
        HStack(spacing: 14) {
            ForEach(dates.indices, id: \.self) { i in
                let date = dates[i]
                Button {
                    model.changePeriod(.day)
                    model.navigate(to: date)
                } label: {
                    VStack(spacing: 6) {
                        Text(Fmt.duration(totals[i])).font(.system(size: 12, weight: .medium)).monospacedDigit()
                        GeometryReader { geo in
                            let values = model.byProject ? Summary(days[i]).projects : Summary(days[i]).sources
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                ForEach(values.keys.sorted(), id: \.self) { key in
                                    Ink.group(key, model: model).opacity(model.filter == nil || model.filter == key ? 1 : 0.18)
                                        .frame(height: (values[key] ?? 0) / peak * geo.size.height)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .background(Ink.rail)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        }.frame(height: 52)
                        Text(Fmt.date(date, "EEE d")).font(.callout).foregroundStyle(Ink.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(date > Date() && !model.sample)
            }
        }.frame(height: 98)
    }
}
