import Foundation
import AVFoundation
import Flutter

/// iOS implementation of TTS using AVSpeechSynthesizer
public class TtsPlugin: NSObject, FlutterPlugin, AVSpeechSynthesizerDelegate {
    private var synthesizer: AVSpeechSynthesizer?
    private var channel: FlutterMethodChannel?
    private var pendingCompletion: FlutterResult?
    private var currentUtterance: AVSpeechUtterance?
    private var isSpeaking = false
    private var availableVoices: [AVSpeechSynthesisVoice] = []
    
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ka_chow_reader/tts", binaryMessenger: registrar.messenger())
        let instance = TtsPlugin()
        instance.channel = channel
        instance.synthesizer = AVSpeechSynthesizer()
        instance.synthesizer?.delegate = instance
        registrar.addMethodCallDelegate(instance, channel: channel)
    }
    
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "initialize":
            initialize(result: result)
        case "speak":
            speak(call: call, result: result)
        case "stop":
            stop(result: result)
        case "pause":
            pause(result: result)
        case "resume":
            resume(result: result)
        case "setLanguage":
            setLanguage(call: call, result: result)
        case "setVoice":
            setVoice(call: call, result: result)
        case "getAvailableLanguages":
            getAvailableLanguages(result: result)
        case "getVoices":
            getVoices(call: call, result: result)
        case "setSpeechRate":
            setSpeechRate(call: call, result: result)
        case "setPitch":
            setPitch(call: call, result: result)
        case "setVolume":
            setVolume(call: call, result: result)
        case "shutdown":
            shutdown(result: result)
        case "isSpeaking":
            result(isSpeaking)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    
    private func initialize(result: @escaping FlutterResult) {
        availableVoices = AVSpeechSynthesisVoice.speechVoices()
        result(true)
    }
    
    private func speak(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing text parameter", details: nil))
            return
        }
        
        let utterance = AVSpeechUtterance(string: text)
        currentUtterance = utterance
        
        // Language
        if let language = args["language"] as? String {
            utterance.voice = AVSpeechSynthesisVoice(language: language)
        }
        
        // Voice
        if let voiceId = args["voiceId"] as? String,
           let voice = availableVoices.first(where: { $0.identifier == voiceId }) {
            utterance.voice = voice
        }
        
        // Rate (0.0 to 1.0, AVSpeechUtterance uses 0.0 to AVSpeechUtteranceMaximumSpeechRate)
        if let rate = args["rate"] as? Double {
            let maxRate = AVSpeechUtteranceMaximumSpeechRate
            let minRate = AVSpeechUtteranceMinimumSpeechRate
            utterance.rate = Float(minRate + (maxRate - minRate) * rate)
        }
        
        // Pitch (0.5 to 2.0)
        if let pitch = args["pitch"] as? Double {
            utterance.pitchMultiplier = Float(pitch)
        }
        
        // Volume (0.0 to 1.0)
        if let volume = args["volume"] as? Double {
            utterance.volume = Float(volume)
        }
        
        isSpeaking = true
        synthesizer?.speak(utterance)
        result(true)
    }
    
    private func stop(result: @escaping FlutterResult) {
        synthesizer?.stopSpeaking(at: .immediate)
        isSpeaking = false
        currentUtterance = nil
        result(true)
    }
    
    private func pause(result: @escaping FlutterResult) {
        synthesizer?.pauseSpeaking(at: .immediate)
        result(true)
    }
    
    private func resume(result: @escaping FlutterResult) {
        if let utterance = currentUtterance {
            synthesizer?.continueSpeaking()
            result(true)
        } else {
            result(false)
        }
    }
    
    private func setLanguage(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let language = args["language"] as? String else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing language parameter", details: nil))
            return
        }
        
        // Store for future utterances
        UserDefaults.standard.set(language, forKey: "tts_default_language")
        result(true)
    }
    
    private func setVoice(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let voiceId = args["voiceId"] as? String else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing voiceId parameter", details: nil))
            return
        }
        
        if let voice = availableVoices.first(where: { $0.identifier == voiceId }) {
            UserDefaults.standard.set(voiceId, forKey: "tts_default_voice")
            result(true)
        } else {
            result(false)
        }
    }
    
    private func getAvailableLanguages(result: @escaping FlutterResult) {
        let languages = availableVoices.map { $0.language }.uniqued()
        result(languages)
    }
    
    private func getVoices(call: FlutterMethodCall, result: @escaping FlutterResult) {
        let language = (call.arguments as? [String: Any])?["language"] as? String
        
        let voices = availableVoices.filter { voice in
            language == nil || voice.language.hasPrefix(language!)
        }.map { voice in
            [
                "id": voice.identifier,
                "name": voice.name,
                "language": voice.language,
                "locale": voice.language, // iOS doesn't expose locale separately
                "isNetwork": false,
                "gender": "unknown"
            ]
        }
        result(voices)
    }
    
    private func setSpeechRate(call: FlutterMethodCall, result: @escaping FlutterResult) {
        // Rate is per-utterance on iOS, but we can store a default
        if let args = call.arguments as? [String: Any],
           let rate = args["rate"] as? Double {
            UserDefaults.standard.set(rate, forKey: "tts_default_rate")
            result(true)
        } else {
            result(false)
        }
    }
    
    private func setPitch(call: FlutterMethodCall, result: @escaping FlutterResult) {
        if let args = call.arguments as? [String: Any],
           let pitch = args["pitch"] as? Double {
            UserDefaults.standard.set(pitch, forKey: "tts_default_pitch")
            result(true)
        } else {
            result(false)
        }
    }
    
    private func setVolume(call: FlutterMethodCall, result: @escaping FlutterResult) {
        if let args = call.arguments as? [String: Any],
           let volume = args["volume"] as? Double {
            UserDefaults.standard.set(volume, forKey: "tts_default_volume")
            result(true)
        } else {
            result(false)
        }
    }
    
    private func shutdown(result: @escaping FlutterResult) {
        synthesizer?.stopSpeaking(at: .immediate)
        isSpeaking = false
        currentUtterance = nil
        result(true)
    }
    
    // MARK: - AVSpeechSynthesizerDelegate
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = false
        currentUtterance = nil
        channel?.invokeMethod("onFinish", arguments: nil)
    }
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        isSpeaking = true
        channel?.invokeMethod("onStart", arguments: nil)
    }
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        channel?.invokeMethod("onPause", arguments: nil)
    }
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        channel?.invokeMethod("onResume", arguments: nil)
    }
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        // For word highlighting - send the range
        let args: [String: Any] = [
            "start": characterRange.location,
            "end": characterRange.location + characterRange.length,
            "text": utterance.speechString
        ]
        channel?.invokeMethod("onWordBoundary", arguments: args)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}