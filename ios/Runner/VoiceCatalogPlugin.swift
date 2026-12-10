import AVFoundation
import Flutter
import UIKit

/// Lists the device's speech voices with their real quality tier and
/// traits, handles Personal Voice authorization, and opens Settings so the
/// user can download Enhanced/Premium voices.
///
/// Kept apart from TtsPlugin on purpose: speaking stays there; this is the
/// catalog. Channel: `ka_chow_reader/voices`.
public class VoiceCatalogPlugin: NSObject, FlutterPlugin {
    private var channel: FlutterMethodChannel?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "ka_chow_reader/voices", binaryMessenger: registrar.messenger())
        let instance = VoiceCatalogPlugin()
        instance.channel = channel
        registrar.addMethodCallDelegate(instance, channel: channel)
        // Voices downloaded in Settings (or a Personal Voice made available)
        // appear without relaunching the app.
        // The notification is iOS 17+; on older systems the list refreshes
        // the next time the screen opens.
        if #available(iOS 17.0, *) {
            NotificationCenter.default.addObserver(
                instance,
                selector: #selector(voicesChanged),
                name: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
                object: nil
            )
        }
    }

    @objc private func voicesChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.channel?.invokeMethod("voicesChanged", arguments: nil)
        }
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "listVoices":
            let language = (call.arguments as? [String: Any])?["language"] as? String
            result(listVoices(language: language))
        case "personalVoiceStatus":
            result(personalVoiceStatus())
        case "requestPersonalVoice":
            requestPersonalVoice(result: result)
        case "openVoiceSettings":
            openSettings(result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func listVoices(language: String?) -> [[String: Any]] {
        let prefix = language?.lowercased()
        return AVSpeechSynthesisVoice.speechVoices().compactMap { voice in
            if let prefix = prefix,
               !voice.language.lowercased().hasPrefix(prefix) {
                return nil
            }
            var personal = false
            var novelty = false
            if #available(iOS 17.0, *) {
                personal = voice.voiceTraits.contains(.isPersonalVoice)
                novelty = voice.voiceTraits.contains(.isNoveltyVoice)
            }
            // Bells, Bubbles, Zarvox and friends are not narrators.
            if novelty { return nil }
            let quality: String
            if #available(iOS 16.0, *), voice.quality == .premium {
                quality = "premium"
            } else if voice.quality == .enhanced {
                quality = "enhanced"
            } else {
                quality = "default"
            }
            let gender: String
            switch voice.gender {
            case .male: gender = "male"
            case .female: gender = "female"
            default: gender = "unknown"
            }
            return [
                "id": voice.identifier,
                "name": voice.name,
                "language": voice.language,
                "quality": quality,
                "gender": gender,
                "isPersonal": personal,
            ]
        }
    }

    private func personalVoiceStatus() -> String {
        if #available(iOS 17.0, *) {
            return Self.describe(AVSpeechSynthesizer.personalVoiceAuthorizationStatus)
        }
        return "unsupported"
    }

    private func requestPersonalVoice(result: @escaping FlutterResult) {
        if #available(iOS 17.0, *) {
            AVSpeechSynthesizer.requestPersonalVoiceAuthorization { status in
                DispatchQueue.main.async {
                    result(Self.describe(status))
                }
            }
        } else {
            result("unsupported")
        }
    }

    @available(iOS 17.0, *)
    private static func describe(
        _ status: AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus
    ) -> String {
        switch status {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .notDetermined: return "notDetermined"
        case .unsupported: return "unsupported"
        @unknown default: return "unsupported"
        }
    }

    /// Opens the Settings app. Apple offers no public URL for
    /// Accessibility › Spoken Content › Voices (the `App-Prefs:` scheme is
    /// private API and gets apps rejected), so this opens Settings at the
    /// app's own page and the UI explains the remaining steps.
    private func openSettings(result: @escaping FlutterResult) {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            result(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
            result(ok)
        }
    }
}
