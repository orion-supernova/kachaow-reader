import ActivityKit
import Flutter
import Foundation

/// `ka_chow_reader/media` on iOS — now only a clean-up.
///
/// Listen mode shows ONE lock-screen player: the system Now Playing card
/// (MPNowPlayingInfoCenter + MPRemoteCommandCenter, set up by TtsPlugin).
/// It is what the lock screen, Control Center, the Dynamic Island, AirPods,
/// CarPlay and the Watch all use. Up to 1.0.32 Listen also started its own
/// Live Activity, which put a second, smaller copy of the same player under
/// it (and its buttons depended on the app process being reachable). The
/// Dart side no longer asks for one (`listenLockScreenSurfaceFor`).
///
/// What remains: end any Listen Live Activity an older version left on the
/// lock screen, remove its cached cover art, and answer the channel so an
/// out-of-date Dart side gets a quiet `false` instead of an error.
public class LiveActivityPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ka_chow_reader/media", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(LiveActivityPlugin(), channel: channel)
        endLeftoverActivities()
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "start", "update", "stop":
            LiveActivityPlugin.endLeftoverActivities()
            result(false)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// Ends every Listen Live Activity still up and deletes the cover
    /// thumbnails they used.
    static func endLeftoverActivities() {
        if #available(iOS 16.2, *) {
            Task {
                for activity in Activity<ListenActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
        if let covers = ListenAppGroup.containerURL?.appendingPathComponent("ListenCovers", isDirectory: true),
           FileManager.default.fileExists(atPath: covers.path) {
            try? FileManager.default.removeItem(at: covers)
        }
    }
}
