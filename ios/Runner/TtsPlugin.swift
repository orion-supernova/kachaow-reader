import Foundation
import AVFoundation
import Flutter
import MediaPlayer
import UIKit

/// iOS implementation of TTS using AVSpeechSynthesizer, plus lock-screen
/// Now Playing metadata and remote transport commands.
public class TtsPlugin: NSObject, FlutterPlugin, AVSpeechSynthesizerDelegate {
    private var synthesizer: AVSpeechSynthesizer?
    private var channel: FlutterMethodChannel?
    private var pendingCompletion: FlutterResult?
    private var currentUtterance: AVSpeechUtterance?
    private var utteranceRequestIds: [ObjectIdentifier: Int] = [:]
    private var isSpeaking = false
    private var availableVoices: [AVSpeechSynthesisVoice] = []
    private var remoteCommandsRegistered = false

    /// Dart's playback state — the SINGLE source of truth for the lock-screen
    /// play/pause button. The synthesizer delegate re-asserts this value
    /// rather than writing its own: an utterance that starts a moment after
    /// the user paused (a `speak` already in flight when `stop` arrives) used
    /// to overwrite the paused card with a stale "playing" rate.
    private var nowPlayingIsPlaying = false

    /// The book title from configureNowPlaying (the album once a chapter
    /// title takes the title line).
    private var nowPlayingBookTitle = ""

    /// Renders calibration utterances silently (never the narrating one).
    private var measuringSynthesizer: AVSpeechSynthesizer?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ka_chow_reader/tts", binaryMessenger: registrar.messenger())
        let instance = TtsPlugin()
        instance.channel = channel
        instance.synthesizer = AVSpeechSynthesizer()
        instance.synthesizer?.delegate = instance
        registrar.addMethodCallDelegate(instance, channel: channel)
        NotificationCenter.default.addObserver(
            instance,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }
        switch type {
        case .began:
            // A call/Siri took the output; stop mid-utterance so the Dart
            // side can restart the sentence cleanly on resume.
            synthesizer?.stopSpeaking(at: .word)
            isSpeaking = false
            channel?.invokeMethod("onInterruption", arguments: ["type": "began"])
        case .ended:
            var shouldResume = false
            if let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    .contains(.shouldResume)
            }
            channel?.invokeMethod(
                "onInterruption",
                arguments: ["type": "ended", "shouldResume": shouldResume]
            )
        @unknown default:
            break
        }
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
        case "deactivateSession":
            deactivateSession(result: result)
        case "configureNowPlaying":
            configureNowPlaying(call: call, result: result)
        case "updateNowPlaying":
            updateNowPlaying(call: call, result: result)
        case "clearNowPlaying":
            clearNowPlaying(result: result)
        case "measureSpeech":
            measureSpeech(call: call, result: result)
        case "isSpeaking":
            result(isSpeaking)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    
    private func initialize(result: @escaping FlutterResult) {
        availableVoices = AVSpeechSynthesisVoice.speechVoices()
        // .playback keeps speech audible with the silent switch on and is
        // required for background audio.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        result(true)
    }
    
    private func speak(call: FlutterMethodCall, result: @escaping FlutterResult) {
        // Last-wins: a new speak displaces any live utterance instead of
        // rejecting. Dart serializes stop→speak, so this only matters on
        // mistimed overlaps — and cutting over beats going silent (a reject
        // used to make the Dart side pause playback entirely). didCancel
        // stays event-silent, so no stray onFinish fires for the loser.
        if isSpeaking {
            synthesizer?.stopSpeaking(at: .immediate)
            if let utterance = currentUtterance {
                utteranceRequestIds.removeValue(forKey: ObjectIdentifier(utterance))
            }
            currentUtterance = nil
            isSpeaking = false
        }

        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing text parameter", details: nil))
            return
        }

        let utterance = AVSpeechUtterance(string: text)
        let requestId = args["requestId"] as? Int
        if let requestId = requestId {
            utteranceRequestIds[ObjectIdentifier(utterance)] = requestId
        }
        currentUtterance = utterance

        // Language
        if let language = args["language"] as? String {
            utterance.voice = AVSpeechSynthesisVoice(language: language)
        }

        // Voice
        if let voiceId = args["voiceId"] as? String,
           let voice = availableVoices.first(where: { $0.identifier == voiceId })
            ?? AVSpeechSynthesisVoice(identifier: voiceId) {
            // The identifier fallback covers voices that appeared after
            // initialize: a Personal Voice authorized later, or an
            // Enhanced/Premium voice downloaded in Settings meanwhile.
            utterance.voice = voice
        }

        // Rate: the NATIVE AVSpeechUtterance rate (0…1, 0.5 = the voice's
        // natural pace). Dart maps WPM onto it with the measured, non-linear
        // curve in lib/features/audio/speech_rate.dart.
        if let rate = args["rate"] as? Double {
            let clamped = min(max(Float(rate), 0), 1)
            let maxRate = AVSpeechUtteranceMaximumSpeechRate
            let minRate = AVSpeechUtteranceMinimumSpeechRate
            utterance.rate = minRate + (maxRate - minRate) * clamped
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
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer?.speak(utterance)
        result(true)
    }
    
    private func stop(result: @escaping FlutterResult) {
        synthesizer?.stopSpeaking(at: .immediate)
        isSpeaking = false
        if let utterance = currentUtterance {
            utteranceRequestIds.removeValue(forKey: ObjectIdentifier(utterance))
        }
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
        // Refresh: voices downloaded in Settings since launch show up.
        availableVoices = AVSpeechSynthesisVoice.speechVoices()

        let voices = availableVoices.filter { voice in
            language == nil || voice.language.hasPrefix(language!)
        }.map { voice -> [String: Any] in
            let quality: String
            if #available(iOS 16.0, *), voice.quality == .premium {
                quality = "premium"
            } else if voice.quality == .enhanced {
                quality = "enhanced"
            } else {
                quality = "default"
            }
            return [
                "id": voice.identifier,
                "name": voice.name,
                "language": voice.language,
                "locale": voice.language, // iOS doesn't expose locale separately
                "isNetwork": false,
                "gender": "unknown",
                "quality": quality,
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
        if let utterance = currentUtterance {
            utteranceRequestIds.removeValue(forKey: ObjectIdentifier(utterance))
        }
        currentUtterance = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        result(true)
    }

    /// Releases the audio session without tearing the plugin down. NOT called
    /// per sentence — `stop` fires on every sentence transition and toggling
    /// the session there would stutter and drop background eligibility.
    private func deactivateSession(result: @escaping FlutterResult) {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        result(true)
    }
    
    // MARK: - Now Playing / remote commands

    private func configureNowPlaying(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let title = args["title"] as? String else {
            result(FlutterError(code: "INVALID_ARGS", message: "Missing title parameter", details: nil))
            return
        }
        let author = args["author"] as? String ?? ""
        let durationSec = args["durationSec"] as? Double ?? 0
        let positionSec = args["positionSec"] as? Double ?? 0

        nowPlayingBookTitle = title
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyAlbumTitle: title,
            MPMediaItemPropertyArtist: author,
            MPMediaItemPropertyPlaybackDuration: durationSec,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionSec,
            MPNowPlayingInfoPropertyPlaybackRate: 0.0,
            // Positions are listening time at the current WPM, so the
            // card's clock advances 1 s per second while playing.
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
        ]
        if let coverPath = args["coverPath"] as? String,
           let image = UIImage(contentsOfFile: coverPath) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        nowPlayingIsPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        registerRemoteCommands()
        result(true)
    }

    private func updateNowPlaying(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
              let args = call.arguments as? [String: Any] else {
            result(false)
            return
        }
        if let positionSec = args["positionSec"] as? Double {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = positionSec
        }
        if let durationSec = args["durationSec"] as? Double {
            info[MPMediaItemPropertyPlaybackDuration] = durationSec
        }
        if let isPlaying = args["isPlaying"] as? Bool {
            nowPlayingIsPlaying = isPlaying
            info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        }
        if let chapter = args["chapter"] as? String {
            // Audiobook convention: chapter as the title, book as album.
            info[MPMediaItemPropertyTitle] = chapter.isEmpty ? nowPlayingBookTitle : chapter
            info[MPMediaItemPropertyAlbumTitle] = nowPlayingBookTitle
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        result(true)
    }

    private func clearNowPlaying(result: @escaping FlutterResult) {
        nowPlayingIsPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        unregisterRemoteCommands()
        result(true)
    }

    private func registerRemoteCommands() {
        guard !remoteCommandsRegistered else { return }
        remoteCommandsRegistered = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "play"])
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "pause"])
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "toggle"])
            return .success
        }
        // Podcast-style circular 15 s skip arrows on the lock screen; the
        // Listen session moves ~15 s of words at the current pace, landing
        // on a sentence start (lib/features/audio/listen_session.dart).
        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "skipForward"])
            return .success
        }
        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "skipBackward"])
            return .success
        }
        // Headphone/car controls still send track commands — honor them too.
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "next"])
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.channel?.invokeMethod("onRemoteCommand", arguments: ["command": "previous"])
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = false
    }

    private func unregisterRemoteCommands() {
        guard remoteCommandsRegistered else { return }
        remoteCommandsRegistered = false
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
    }

    // MARK: - Pace calibration

    /// Renders the text at rate 0.5 (the voice's natural pace) without
    /// playing it and returns the seconds of speech, silence trimmed.
    private func measureSpeech(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let text = args["text"] as? String, !text.isEmpty else {
            result(nil)
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        if let language = args["language"] as? String {
            utterance.voice = AVSpeechSynthesisVoice(language: language)
        }
        if let voiceId = args["voiceId"] as? String,
           let voice = AVSpeechSynthesisVoice(identifier: voiceId) {
            utterance.voice = voice
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        let synth = AVSpeechSynthesizer()
        measuringSynthesizer = synth
        var frames = 0.0
        var sampleRate = 0.0
        var first = -1.0
        var last = 0.0
        var replied = false
        var idleWork: DispatchWorkItem?
        let finish: () -> Void = { [weak self] in
            guard !replied else { return }
            replied = true
            self?.measuringSynthesizer = nil
            if sampleRate > 0, first >= 0, last > first {
                result((last - first) / sampleRate)
            } else {
                result(nil)
            }
        }
        // write() reports the end with an empty buffer, but some voices
        // deliver more than one segment — settle on a short idle instead.
        func armIdle() {
            idleWork?.cancel()
            let work = DispatchWorkItem { finish() }
            idleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { finish() }
        synth.write(utterance) { buffer in
            DispatchQueue.main.async {
                guard !replied else { return }
                if let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 {
                    sampleRate = pcm.format.sampleRate
                    let n = Int(pcm.frameLength)
                    if let f = pcm.floatChannelData?[0] {
                        for i in 0..<n where abs(f[i]) > 0.01 {
                            if first < 0 { first = frames + Double(i) }
                            last = frames + Double(i)
                        }
                    } else if let s = pcm.int16ChannelData?[0] {
                        for i in 0..<n where abs(Int(s[i])) > 300 {
                            if first < 0 { first = frames + Double(i) }
                            last = frames + Double(i)
                        }
                    }
                    frames += Double(n)
                }
                armIdle()
            }
        }
    }

    private func setNowPlayingRate(_ rate: Double) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyPlaybackRate] = rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Re-states Dart's playback intent on the lock screen. Called from every
    /// synthesizer transition so that an utterance starting, cancelling or
    /// finishing can never leave the card contradicting the app.
    private func syncNowPlayingRate() {
        setNowPlayingRate(nowPlayingIsPlaying ? 1.0 : 0.0)
    }

    // MARK: - AVSpeechSynthesizerDelegate
    
    private func requestId(for utterance: AVSpeechUtterance) -> Int? {
        utteranceRequestIds[ObjectIdentifier(utterance)]
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let requestId = requestId(for: utterance)
        isSpeaking = false
        currentUtterance = nil
        utteranceRequestIds.removeValue(forKey: ObjectIdentifier(utterance))
        syncNowPlayingRate()
        var args: [String: Any] = [:]
        if let requestId = requestId { args["requestId"] = requestId }
        channel?.invokeMethod("onFinish", arguments: args)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let requestId = requestId(for: utterance)
        isSpeaking = true
        syncNowPlayingRate()
        var args: [String: Any] = [:]
        if let requestId = requestId { args["requestId"] = requestId }
        channel?.invokeMethod("onStart", arguments: args)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        // Cancellation is Dart-initiated (stop between sentences) — reset
        // state but send no event; the Dart side treats it as its own stop.
        isSpeaking = false
        currentUtterance = nil
        utteranceRequestIds.removeValue(forKey: ObjectIdentifier(utterance))
        syncNowPlayingRate()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        nowPlayingIsPlaying = false
        syncNowPlayingRate()
        channel?.invokeMethod("onPause", arguments: nil)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        nowPlayingIsPlaying = true
        syncNowPlayingRate()
        channel?.invokeMethod("onResume", arguments: nil)
    }
    
    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        // For word highlighting - send the range
        var args: [String: Any] = [
            "start": characterRange.location,
            "end": characterRange.location + characterRange.length,
            "text": utterance.speechString
        ]
        if let requestId = requestId(for: utterance) { args["requestId"] = requestId }
        channel?.invokeMethod("onWordBoundary", arguments: args)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}