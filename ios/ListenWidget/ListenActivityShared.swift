// Shared by the Runner app and the ListenWidget extension (member of both
// targets): the Live Activity's data model, the App Group helpers and the
// lock-screen App Intents.
//
// The intents are `LiveActivityIntent`s: when a button on the Live Activity
// is tapped, the system runs `perform()` IN THE APP'S PROCESS (launching it
// in the background if needed), where `ListenCommandCenter.handler` is wired
// to the Flutter side by LiveActivityPlugin. In the extension process the
// handler stays nil — the extension only renders.

import ActivityKit
import AppIntents
import Foundation

/// App Group shared by the app and the widget extension (cover art).
enum ListenAppGroup {
    static let identifier = "group.com.walhallaa.kachaowReader.v02"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static func coverURL(named name: String) -> URL? {
        containerURL?.appendingPathComponent("ListenCovers", isDirectory: true)
            .appendingPathComponent(name)
    }
}

@available(iOS 16.1, *)
struct ListenActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var chapterTitle: String
        var chapterLabel: String
        var bookProgress: Double
        var chapterProgress: Double
        var isPlaying: Bool
        var speedLabel: String
        /// "off" | "countdown" | "endOfChapter"
        var sleepMode: String
        var sleepLabel: String
        /// When the sleep countdown fires (countdown mode) or the chapter
        /// ends at the current pace (end-of-chapter mode).
        var sleepEndsAt: Date?
        /// When the chapter ends at the current pace, if playing.
        var chapterEndsAt: Date?
        var chapterRemainingSec: Double
        /// Pro: lock-screen sleep-timer editing.
        var richControls: Bool
    }

    var bookId: String
    var title: String
    var author: String
    /// File name of the cover thumbnail in the App Group, if any.
    var coverFile: String?
}

/// Routes intent taps to the running Flutter app (set by the app only).
enum ListenCommandCenter {
    @MainActor static var handler: ((String) -> Void)?

    @MainActor static func send(_ command: String) {
        handler?(command)
    }
}

@available(iOS 17.0, *)
struct ListenTogglePlaybackIntent: AudioPlaybackIntent, LiveActivityIntent {
    static var title: LocalizedStringResource = "Play or Pause"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await ListenCommandCenter.send("toggle")
        return .result()
    }
}

@available(iOS 17.0, *)
struct ListenSkipIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Skip"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Forward")
    var forward: Bool

    init() { forward = true }
    init(forward: Bool) { self.forward = forward }

    func perform() async throws -> some IntentResult {
        await ListenCommandCenter.send(forward ? "skipForward" : "skipBackward")
        return .result()
    }
}

@available(iOS 17.0, *)
struct ListenSleepAdjustIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Adjust Sleep Timer"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Add")
    var add: Bool

    init() { add = true }
    init(add: Bool) { self.add = add }

    func perform() async throws -> some IntentResult {
        await ListenCommandCenter.send(add ? "sleepPlus" : "sleepMinus")
        return .result()
    }
}

@available(iOS 17.0, *)
struct ListenCycleSpeedIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Change Speed"
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await ListenCommandCenter.send("cycleSpeed")
        return .result()
    }
}
