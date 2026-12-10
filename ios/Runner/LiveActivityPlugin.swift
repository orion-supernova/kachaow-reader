import ActivityKit
import Flutter
import Foundation
import UIKit

/// `ka_chow_reader/media` on iOS: the Listen-mode Live Activity (lock screen
/// + Dynamic Island), driven by the Dart `ListenSession`.
///
/// Own MethodChannel rather than the `live_activities` package: we need a
/// typed `ActivityAttributes` shared with the widget, `LiveActivityIntent`
/// buttons that call back into the running narrator (the package has no
/// intent story and models state as a loose UserDefaults dictionary), and
/// one channel shape shared with the Android media notification.
///
/// Lock-screen buttons are `LiveActivityIntent`s (ios/ListenWidget/
/// ListenActivityShared.swift); the system runs them in THIS process and
/// they arrive here through `ListenCommandCenter`, then go to Dart as
/// `onCommand`.
public class LiveActivityPlugin: NSObject, FlutterPlugin {
    private var channel: FlutterMethodChannel?
    /// Type-erased `Activity<ListenActivityAttributes>` (iOS 16.2+).
    private var activity: Any?
    private var lastArgs: [String: Any] = [:]

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ka_chow_reader/media", binaryMessenger: registrar.messenger())
        let instance = LiveActivityPlugin()
        instance.channel = channel
        registrar.addMethodCallDelegate(instance, channel: channel)
        Task { @MainActor in
            ListenCommandCenter.handler = { [weak instance] command in
                instance?.channel?.invokeMethod("onCommand", arguments: ["command": command])
            }
        }
        if #available(iOS 16.2, *) {
            // A previous run may have left an activity behind (crash, kill):
            // it can't be driven any more, so end it.
            Task {
                for stale in Activity<ListenActivityAttributes>.activities {
                    await stale.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "start":
            lastArgs = args
            if #available(iOS 16.2, *) {
                Task { @MainActor in
                    await self.startActivity(args)
                    result(true)
                }
            } else {
                result(false)
            }
        case "update":
            lastArgs = args
            if #available(iOS 16.2, *) {
                Task { @MainActor in
                    await self.updateActivity(args)
                    result(true)
                }
            } else {
                result(false)
            }
        case "stop":
            lastArgs = [:]
            if #available(iOS 16.2, *) {
                Task { @MainActor in
                    await self.endActivity()
                    result(true)
                }
            } else {
                result(false)
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Activity lifecycle

    @available(iOS 16.2, *)
    private var current: Activity<ListenActivityAttributes>? {
        get { activity as? Activity<ListenActivityAttributes> }
        set { activity = newValue }
    }

    @available(iOS 16.2, *)
    @MainActor
    private func startActivity(_ args: [String: Any]) async {
        await endActivity()
        // The Live Activity is the Pro surface (ProFeature.liveActivity).
        guard (args["richControls"] as? Bool) == true else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let bookId = args["bookId"] as? String ?? ""
        let attributes = ListenActivityAttributes(
            bookId: bookId,
            title: args["title"] as? String ?? "",
            author: args["author"] as? String ?? "",
            coverFile: writeCoverThumbnail(path: args["coverPath"] as? String, bookId: bookId)
        )
        do {
            current = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: contentState(args), staleDate: nil),
                pushType: nil
            )
        } catch {
            NSLog("Listen Live Activity request failed: \(error)")
        }
    }

    @available(iOS 16.2, *)
    @MainActor
    private func updateActivity(_ args: [String: Any]) async {
        let rich = (args["richControls"] as? Bool) == true
        guard let activity = current, activity.activityState == .active else {
            // Pro just unlocked (or the user re-enabled Live Activities):
            // bring it up. Requests only succeed with the app in front.
            if rich, UIApplication.shared.applicationState == .active {
                await startActivity(args)
            }
            return
        }
        if !rich {
            await endActivity()
            return
        }
        await activity.update(ActivityContent(state: contentState(args), staleDate: nil))
    }

    @available(iOS 16.2, *)
    @MainActor
    private func endActivity() async {
        let all = Activity<ListenActivityAttributes>.activities
        current = nil
        for a in all {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    @available(iOS 16.2, *)
    private func contentState(_ args: [String: Any]) -> ListenActivityAttributes.ContentState {
        func date(_ key: String) -> Date? {
            guard let ms = args[key] as? NSNumber else { return nil }
            return Date(timeIntervalSince1970: ms.doubleValue / 1000)
        }
        let playing = args["isPlaying"] as? Bool ?? false
        return ListenActivityAttributes.ContentState(
            chapterTitle: args["chapterTitle"] as? String ?? "",
            chapterLabel: args["chapterLabel"] as? String ?? "",
            bookProgress: (args["bookProgress"] as? NSNumber)?.doubleValue ?? 0,
            chapterProgress: (args["chapterProgress"] as? NSNumber)?.doubleValue ?? 0,
            isPlaying: playing,
            speedLabel: args["speedLabel"] as? String ?? "",
            sleepMode: args["sleepMode"] as? String ?? "off",
            sleepLabel: args["sleepLabel"] as? String ?? "",
            sleepEndsAt: date("sleepEndsAtMs"),
            chapterEndsAt: playing ? date("chapterEndsAtMs") : nil,
            chapterRemainingSec: (args["chapterRemainingSec"] as? NSNumber)?.doubleValue ?? 0,
            richControls: args["richControls"] as? Bool ?? false
        )
    }

    /// Writes a small JPEG of the cover into the App Group so the widget
    /// extension can show it (Live Activity payloads can't carry images).
    /// Returns the file name, or nil without a cover / App Group.
    private func writeCoverThumbnail(path: String?, bookId: String) -> String? {
        guard let path, let image = UIImage(contentsOfFile: path) else { return nil }
        let safeId = bookId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "book"
        let name = "cover-\(safeId).jpg"
        guard let url = ListenAppGroup.coverURL(named: name) else { return nil }
        let maxSide: CGFloat = 180
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let thumb = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = thumb.jpegData(compressionQuality: 0.8) else { return nil }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return name
        } catch {
            NSLog("Listen cover thumbnail failed: \(error)")
            return nil
        }
    }
}
