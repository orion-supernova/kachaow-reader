// Shared by the Runner app and the ListenWidget extension (member of both
// targets): the App Group helpers, and the attributes type of the Listen
// Live Activity that versions up to 1.0.32 started.
//
// Listen no longer starts a Live Activity — the system Now Playing card is
// the one lock-screen player (see LiveActivityPlugin.swift). The attributes
// type stays only so the app can find and end an activity an older version
// left behind; its fields must keep their names to decode those.

import ActivityKit
import Foundation

/// App Group shared by the app and the widget extension.
enum ListenAppGroup {
    static let identifier = "group.com.walhallaa.kachaowReader.v02"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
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
        var sleepMode: String
        var sleepLabel: String
        var sleepEndsAt: Date?
        var chapterEndsAt: Date?
        var chapterRemainingSec: Double
        var richControls: Bool
    }

    var bookId: String
    var title: String
    var author: String
    var coverFile: String?
}
