import SwiftUI
import TrackerCore

enum Ink {
    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(value >> 16) / 255,
                           green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255, alpha: 1)
        })
    }
    static let paper = color(0xF6F4EF,0x18191B)
    static let rail = color(0xECEAE4,0x242529)
    static let track = color(0xE4E1D9,0x37383E)
    static let secondary = color(0x62665F,0xB8BABE)
    static let accent = color(0x24466E,0x8FB0D8)
    static let empty = color(0xD0CBC0,0x99958D)
    static let palette = [color(0x7A9E7E,0x94C098),color(0xC0705A,0xE99078),color(0xC9A34E,0xE2BD65),
                          color(0x698BA8,0x83ADD6),color(0xAD7893,0xE6A4BC),color(0x9383B0,0xBCADF5),
                          color(0x5FA09F,0x76BFBD),color(0xA69770,0xD0BE90)]
    @MainActor static func group(_ name: String, model: TrackerModel) -> Color {
        if name.isEmpty { return empty }
        let hash = name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0x7fffffff }
        let number = (model.byProject ? model.preferences.projects : model.sourceOrder).firstIndex(of: name) ?? hash
        return palette[number % palette.count]
    }
    static func label(_ value: String) -> String { value.isEmpty ? "Unassigned" : value }
    @MainActor static func key(_ block: Block, _ model: TrackerModel) -> String {
        model.byProject ? block.activity.project : block.activity.source
    }
}

enum Fmt {
    static func duration(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds == 0 { return interval > 0 ? "< 1 s" : "0 min" }
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        return String(format: "%dh %02dm", seconds / 3600, (seconds / 60) % 60)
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
    @MainActor static func heading(_ model: TrackerModel) -> String {
        let range = model.range
        if model.period == .day {
            let str = date(model.day, "EEEE, MMMM d, yyyy")
            return str.prefix(1).uppercased() + str.dropFirst()
        }
        return date(range.start, "d MMM") + " – " + date(range.end-1, "d MMM yyyy")
    }
}

struct TrackerButton: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 33)
            .foregroundStyle(filled ? Color.white : Color.primary)
            .background(filled ? Color(red: 0.14,green: 0.27,blue: 0.43) : Ink.track, in: RoundedRectangle(cornerRadius: 9))
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle())
    }
}

struct AppGlyph: View {
    let activity: Activity
    var body: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: activity.bundle) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.accent)
            }
        }.frame(width: 24,height: 24)
    }

    private var symbol: String {
        if !activity.domain.isEmpty { return "globe" }
        switch activity.app {
        case "Figma": return "paintbrush.pointed"
        case "Slack": return "bubble.left.and.bubble.right"
        case "Calendar": return "calendar"
        default: return "chevron.left.forwardslash.chevron.right"
        }
    }
}
