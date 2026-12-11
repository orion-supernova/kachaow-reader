// The home-screen (small, medium) and lock-screen (circular, rectangular)
// reading widget: today's goal ring, the streak flame and the book in
// progress, with a tap that continues it.
//
// The app writes a snapshot into the App Group (ReadingWidgetShared.swift)
// whenever goal progress, the streak or the current book changes, and
// reloads this widget's timeline. The snapshot carries today and the next
// two days, so the timeline has an entry at each local midnight: the ring
// empties and a lapsed streak goes out with the app closed.
//
// Colours follow the system appearance: Atelier (warm paper, ink, letter-
// press red) in light mode, Obsidian (graphite, warm ink, ORP red) in dark.

import SwiftUI
import WidgetKit

// MARK: - Timeline

struct ReadingEntry: TimelineEntry {
    let date: Date
    let snapshot: ReadingSnapshot
    let day: ReadingSnapshot.Day?

    var minutes: Int { day?.minutes ?? 0 }
    var streak: Int { day?.streak ?? 0 }
    var goal: Int { max(snapshot.goalMinutes, 1) }
    var progress: Double { Double(minutes) / Double(goal) }
    var goalMet: Bool { minutes >= goal }

    var url: URL {
        if let book = snapshot.book { return ReadingWidgetLink.book(book.id) }
        return ReadingWidgetLink.library
    }

    static func at(_ date: Date, snapshot: ReadingSnapshot) -> ReadingEntry {
        ReadingEntry(date: date, snapshot: snapshot, day: snapshot.day(at: date))
    }
}

struct ReadingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingEntry {
        .at(Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ReadingEntry) -> Void) {
        completion(.at(Date(), snapshot: ReadingStore.current))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingEntry>) -> Void) {
        let now = Date()
        let snapshot = ReadingStore.current
        var entries = [ReadingEntry.at(now, snapshot: snapshot)]
        for midnight in snapshot.changeDates(after: now) {
            entries.append(.at(midnight, snapshot: snapshot))
        }
        // After the last day the widget is at rest (empty ring, no
        // streak); the app reloads the timeline whenever anything changes.
        completion(Timeline(entries: entries, policy: .never))
    }
}

private enum ReadingStore {
    static var current: ReadingSnapshot { ReadingWidgetStore.load() ?? .placeholder }
}

// MARK: - Widget

struct ReadingWidget: Widget {
    private static var turkish: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ReadingWidgetStore.kind, provider: ReadingProvider()) { entry in
            ReadingWidgetView(entry: entry)
        }
        .configurationDisplayName(Self.turkish ? "Okuma" : "Reading")
        .description(
            Self.turkish
                ? "Günlük hedefin, serin ve okuduğun kitap. Dokun, kaldığın yerden devam et."
                : "Your daily goal, your streak and the book you're reading. Tap to pick up where you left off."
        )
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - Palette

private struct Palette {
    let canvas: Color
    let raised: Color
    let ink: Color
    let inkMuted: Color
    let inkFaint: Color
    let accent: Color
    let track: Color
    let hairline: Color

    static func of(_ scheme: ColorScheme) -> Palette {
        scheme == .dark ? obsidian : atelier
    }

    static let obsidian = Palette(
        canvas: Color(hex: 0x17171D),
        raised: Color(hex: 0x24242C),
        ink: Color(hex: 0xF2EEE6),
        inkMuted: Color(hex: 0xA8A399),
        inkFaint: Color(hex: 0x8B877E),
        accent: Color(hex: 0xE53E3E),
        track: Color.white.opacity(0.10),
        hairline: Color(hex: 0x2A2A33)
    )

    static let atelier = Palette(
        canvas: Color(hex: 0xFDFAF3),
        raised: Color(hex: 0xF1EADD),
        ink: Color(hex: 0x1F1B16),
        inkMuted: Color(hex: 0x5F584E),
        inkFaint: Color(hex: 0x736B5E),
        accent: Color(hex: 0xC93030),
        track: Color.black.opacity(0.07),
        hairline: Color(hex: 0xDDD4C3)
    )
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Views

struct ReadingWidgetView: View {
    let entry: ReadingEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        Group {
            switch family {
            case .accessoryCircular:
                CircularAccessory(entry: entry)
                    .widgetBackground(Color.clear, accessory: true)
            case .accessoryRectangular:
                RectangularAccessory(entry: entry)
                    .widgetBackground(Color.clear, accessory: true)
            case .systemMedium:
                MediumView(entry: entry, p: p)
                    .widgetBackground(p.canvas)
            default:
                SmallView(entry: entry, p: p)
                    .widgetBackground(p.canvas)
            }
        }
        .widgetURL(entry.url)
    }
}

private extension View {
    /// iOS 17 wants the background declared (so the system can drop it in
    /// StandBy and tinted modes); iOS 16 just paints it.
    @ViewBuilder
    func widgetBackground(_ color: Color, accessory: Bool = false) -> some View {
        if #available(iOS 17.0, *) {
            if accessory {
                containerBackground(for: .widget) { AccessoryWidgetBackground() }
            } else {
                containerBackground(for: .widget) { color }
            }
        } else if accessory {
            self
        } else {
            padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).background(color)
        }
    }
}

/// The goal ring with today's minutes inside.
private struct GoalRing: View {
    let entry: ReadingEntry
    let p: Palette
    let size: CGFloat
    let line: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(p.track, lineWidth: line)
            if entry.progress > 0 {
                Circle()
                    .trim(from: 0, to: min(entry.progress, 1))
                    .stroke(p.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: -1) {
                Text("\(entry.minutes)")
                    .font(.system(size: size * 0.32, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(p.ink)
                    .minimumScaleFactor(0.6)
                Text("/\(entry.goal) \(entry.snapshot.labels.minuteUnit)")
                    .font(.system(size: max(9, size * 0.15), weight: .medium).monospacedDigit())
                    .foregroundStyle(p.inkMuted)
                    .minimumScaleFactor(0.6)
            }
            .lineLimit(1)
            .padding(line + 2)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(entry.minutes)/\(entry.goal) \(entry.snapshot.labels.minuteUnit)"))
    }
}

/// The app's streak flame (StreakFlamePainter in Dart), in SwiftUI.
private struct FlameShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + w * x, y: r.minY + h * y) }
        var path = Path()
        path.move(to: pt(0.5, 0))
        path.addCurve(to: pt(0.86, 0.72), control1: pt(0.62, 0.28), control2: pt(0.98, 0.38))
        path.addCurve(to: pt(0.5, 1), control1: pt(0.80, 0.92), control2: pt(0.62, 1))
        path.addCurve(to: pt(0.16, 0.62), control1: pt(0.30, 1), control2: pt(0.14, 0.86))
        path.addCurve(to: pt(0.34, 0.24), control1: pt(0.18, 0.46), control2: pt(0.34, 0.42))
        path.addCurve(to: pt(0.5, 0), control1: pt(0.40, 0.16), control2: pt(0.46, 0.08))
        path.closeSubpath()
        return path
    }
}

private struct TongueShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + w * x, y: r.minY + h * y) }
        var path = Path()
        path.move(to: pt(0.5, 0.55))
        path.addCurve(to: pt(0.58, 0.9), control1: pt(0.62, 0.68), control2: pt(0.66, 0.78))
        path.addCurve(to: pt(0.4, 0.9), control1: pt(0.54, 0.96), control2: pt(0.44, 0.96))
        path.addCurve(to: pt(0.5, 0.55), control1: pt(0.33, 0.79), control2: pt(0.4, 0.66))
        path.closeSubpath()
        return path
    }
}

private struct Flame: View {
    let lit: Bool
    let color: Color
    let width: CGFloat

    var body: some View {
        ZStack {
            if lit {
                FlameShape().fill(color)
                TongueShape().fill(Color.white.opacity(0.85))
            } else {
                FlameShape().stroke(color, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            }
        }
        .frame(width: width, height: width * 1.25)
        .accessibilityHidden(true)
    }
}

private struct StreakCount: View {
    let entry: ReadingEntry
    let p: Palette
    let size: CGFloat

    var body: some View {
        let lit = entry.streak > 0
        HStack(alignment: .center, spacing: 5) {
            Flame(lit: lit, color: lit ? p.accent : p.inkFaint, width: size * 0.62)
            Text("\(entry.streak)")
                .font(.system(size: size, weight: .semibold, design: .serif).monospacedDigit())
                .foregroundStyle(lit ? p.ink : p.inkFaint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.day?.streakLabel ?? "\(entry.streak)"))
    }
}

private struct ContinueLine: View {
    let text: String
    let p: Palette

    var body: some View {
        HStack(spacing: 3) {
            Text(text)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(p.accent)
        .lineLimit(1)
    }
}

private struct Cover: View {
    let book: ReadingSnapshot.Book?
    let p: Palette
    let size: CGSize

    var body: some View {
        Group {
            if let file = book?.coverFile, let url = ReadingWidgetStore.coverURL(named: file),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    p.raised
                    Image(systemName: book == nil ? "books.vertical" : "book.closed.fill")
                        .font(.system(size: size.width * 0.36, weight: .semibold))
                        .foregroundStyle(p.accent)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(p.hairline, lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}

private struct SmallView: View {
    let entry: ReadingEntry
    let p: Palette

    var body: some View {
        let labels = entry.snapshot.labels
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                GoalRing(entry: entry, p: p, size: 56, line: 5)
                Spacer(minLength: 4)
                StreakCount(entry: entry, p: p, size: 22)
                    .padding(.top, 2)
            }
            Spacer(minLength: 6)
            if let book = entry.snapshot.book {
                Text(book.title)
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .foregroundStyle(p.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                ContinueLine(text: labels.continueLabel, p: p).padding(.top, 3)
            } else {
                Text(labels.emptyTitle)
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                    .foregroundStyle(p.ink)
                    .lineLimit(2)
                ContinueLine(text: labels.openLibrary, p: p).padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumView: View {
    let entry: ReadingEntry
    let p: Palette

    var body: some View {
        let labels = entry.snapshot.labels
        HStack(alignment: .center, spacing: 14) {
            Cover(book: entry.snapshot.book, p: p, size: CGSize(width: 70, height: 104))
            VStack(alignment: .leading, spacing: 3) {
                if let book = entry.snapshot.book {
                    Text(book.title)
                        .font(.system(size: 16, weight: .semibold, design: .serif))
                        .foregroundStyle(p.ink)
                        .lineLimit(2)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.inkMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    BookProgress(value: book.progress, p: p)
                    ContinueLine(text: labels.continueLabel, p: p).padding(.top, 4)
                } else {
                    Text(labels.emptyTitle)
                        .font(.system(size: 16, weight: .semibold, design: .serif))
                        .foregroundStyle(p.ink)
                        .lineLimit(2)
                    Text(labels.emptyBody)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(p.inkMuted)
                        .lineLimit(3)
                    Spacer(minLength: 4)
                    ContinueLine(text: labels.openLibrary, p: p)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            Rectangle().fill(p.hairline).frame(width: 0.5).padding(.vertical, 6)
            VStack(spacing: 8) {
                GoalRing(entry: entry, p: p, size: 66, line: 6)
                if entry.goalMet {
                    Text(labels.goalMet)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                StreakCount(entry: entry, p: p, size: 18)
            }
            .frame(width: 76)
        }
    }
}

private struct BookProgress: View {
    let value: Double
    let p: Palette

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.track)
                    Capsule().fill(p.accent)
                        .frame(width: max(3, geo.size.width * min(max(value, 0), 1)))
                }
            }
            .frame(height: 3)
            Text("\(Int((value * 100).rounded(.down)))%")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(p.inkFaint)
        }
    }
}

// MARK: - Lock screen

private struct CircularAccessory: View {
    let entry: ReadingEntry

    var body: some View {
        Gauge(value: min(entry.progress, 1)) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: 0) {
                Image(systemName: entry.streak > 0 ? "flame.fill" : "flame")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(entry.streak)")
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .accessibilityLabel(Text(entry.day?.streakLabel ?? ""))
        .accessibilityValue(Text("\(entry.minutes)/\(entry.goal) \(entry.snapshot.labels.minuteUnit)"))
    }
}

private struct RectangularAccessory: View {
    let entry: ReadingEntry

    var body: some View {
        let labels = entry.snapshot.labels
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: entry.streak > 0 ? "flame.fill" : "flame")
                Text("\(entry.streak)")
                Text("·").foregroundStyle(.secondary)
                Text("\(entry.minutes)/\(entry.goal) \(labels.minuteUnit)")
            }
            .font(.system(size: 14, weight: .semibold).monospacedDigit())
            .widgetAccentable()
            Text(entry.snapshot.book?.title ?? labels.emptyTitle)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            ProgressView(value: min(entry.progress, 1))
                .tint(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
