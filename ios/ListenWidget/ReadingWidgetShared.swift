// Shared by the Runner app and the ListenWidget extension (member of both
// targets): the home-screen reading widget's snapshot, where it lives in
// the App Group, and the links its taps open.
//
// The app writes the snapshot (HomeWidgetPlugin.swift, from the Dart
// `HomeWidgetSnapshot` in lib/features/home_widget/); the extension only
// reads it (ReadingWidget.swift).

import Foundation

enum ReadingWidgetStore {
    /// WidgetKit kind of the home-screen / lock-screen reading widget.
    static let kind = "KaChaowReadingWidget"

    static var directoryURL: URL? {
        ListenAppGroup.containerURL?.appendingPathComponent("ReadingWidget", isDirectory: true)
    }

    static var snapshotURL: URL? {
        directoryURL?.appendingPathComponent("snapshot.json")
    }

    static func coverURL(named name: String) -> URL? {
        directoryURL?.appendingPathComponent(name)
    }

    static func load() -> ReadingSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ReadingSnapshot.self, from: data)
    }
}

/// Links a widget tap opens the app with (parsed in Dart by
/// `HomeWidgetLink`).
enum ReadingWidgetLink {
    static let scheme = "kachaow"
    static let host = "widget"

    static func book(_ id: String) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = host
        c.path = "/book"
        c.queryItems = [URLQueryItem(name: "id", value: id)]
        return c.url ?? library
    }

    static let library = URL(string: "\(scheme)://\(host)/library")!

    static func matches(_ url: URL) -> Bool {
        url.scheme == scheme && url.host == host
    }
}

/// Mirrors `HomeWidgetSnapshot.toJson()` (Dart).
struct ReadingSnapshot: Codable {
    struct Day: Codable {
        /// yyyy-MM-dd, local calendar date.
        var day: String
        var minutes: Int
        var streak: Int
        var streakLabel: String
    }

    struct Book: Codable {
        var id: String
        var title: String
        var author: String
        var progress: Double
        /// Thumbnail file name in the App Group, added by the app's plugin.
        var coverFile: String?
    }

    struct Labels: Codable {
        var continueLabel: String
        var emptyTitle: String
        var emptyBody: String
        var openLibrary: String
        var minuteUnit: String
        var goalMet: String

        enum CodingKeys: String, CodingKey {
            case continueLabel = "continue"
            case emptyTitle, emptyBody, openLibrary, minuteUnit, goalMet
        }
    }

    var v: Int
    var goalMinutes: Int
    var days: [Day]
    var book: Book?
    var labels: Labels

    /// yyyy-MM-dd of [date] in the device's current calendar and zone.
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The entry to show on [date]: the latest one whose day has begun.
    /// Past the last, the last (an empty ring, no streak); before the
    /// first (the clock went back), the first.
    func day(at date: Date, calendar: Calendar = .current) -> Day? {
        let key = Self.dayKey(date, calendar: calendar)
        return days.last(where: { $0.day <= key }) ?? days.first
    }

    /// Local midnights at which the shown day changes, after [date].
    func changeDates(after date: Date, calendar: Calendar = .current) -> [Date] {
        let parser = DateFormatter()
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        return days.compactMap { parser.date(from: $0.day) }
            .map { calendar.startOfDay(for: $0) }
            .filter { $0 > date }
    }

    /// What a freshly installed widget shows before the app has written
    /// anything (in the device language: the app's isn't known yet).
    static var placeholder: ReadingSnapshot {
        let tr = Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") ?? false
        return ReadingSnapshot(
            v: 1,
            goalMinutes: 20,
            days: [Day(day: dayKey(Date()), minutes: 0, streak: 0, streakLabel: "")],
            book: nil,
            labels: Labels(
                continueLabel: tr ? "Devam et" : "Continue",
                emptyTitle: tr ? "Henüz açık kitap yok" : "Nothing open yet",
                emptyBody: tr ? "Bir kitap aç, seni burada beklesin." : "Open a book and it waits for you here.",
                openLibrary: tr ? "Kitaplık" : "Library",
                minuteUnit: tr ? "dk" : "min",
                goalMet: tr ? "Hedefe ulaştın" : "Goal met"
            )
        )
    }
}
