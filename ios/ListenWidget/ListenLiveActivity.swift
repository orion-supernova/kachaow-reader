// The Listen-mode Live Activity: lock screen banner + Dynamic Island.
//
// Layout notes
//  * Countdowns use `Text(timerInterval:)` anchored to absolute dates, so
//    they tick on the lock screen with no per-second updates from the app.
//  * Buttons are `Button(intent:)` (iOS 17+); on 16.x the activity renders
//    the same information without controls.

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Palette (Ka-Chaow Obsidian: warm ink on deep graphite, red spice)

private enum Ka {
    static let canvas = Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x19 / 255)
    static let raised = Color(red: 0x24 / 255, green: 0x24 / 255, blue: 0x2C / 255)
    static let ink = Color(red: 0xF2 / 255, green: 0xEE / 255, blue: 0xE6 / 255)
    static let inkMuted = Color(red: 0xA8 / 255, green: 0xA3 / 255, blue: 0x99 / 255)
    static let accent = Color(red: 0xE5 / 255, green: 0x3E / 255, blue: 0x3E / 255)
    static let track = Color.white.opacity(0.14)
}

@available(iOS 16.2, *)
struct ListenLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ListenActivityAttributes.self) { context in
            ListenLockScreenView(context: context)
                .activityBackgroundTint(Ka.canvas.opacity(0.92))
                .activitySystemActionForegroundColor(Ka.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CoverView(file: context.attributes.coverFile, size: CGSize(width: 44, height: 62), radius: 8)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimeLeftBadge(state: context.state, compact: false)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Ka.ink)
                            .lineLimit(1)
                        Text(chapterLine(context.state))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Ka.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        ProgressBar(value: context.state.chapterProgress)
                        ControlsRow(state: context.state, showSleep: true)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                CoverView(file: context.attributes.coverFile, size: CGSize(width: 20, height: 26), radius: 4)
            } compactTrailing: {
                CompactTrailing(state: context.state)
            } minimal: {
                MinimalView(state: context.state)
            }
            .keylineTint(Ka.accent)
        }
    }
}

@available(iOS 16.2, *)
private func chapterLine(_ state: ListenActivityAttributes.ContentState) -> String {
    if state.chapterTitle.isEmpty { return state.chapterLabel }
    return state.chapterTitle
}

// MARK: - Lock screen

@available(iOS 16.2, *)
struct ListenLockScreenView: View {
    let context: ActivityViewContext<ListenActivityAttributes>

    var body: some View {
        let state = context.state
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                CoverView(file: context.attributes.coverFile, size: CGSize(width: 46, height: 66), radius: 7)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(context.attributes.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Ka.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        SpeedChip(state: state)
                    }
                    Text(chapterLine(state))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Ka.inkMuted)
                        .lineLimit(1)
                    ProgressBar(value: state.chapterProgress)
                        .padding(.top, 5)
                    HStack {
                        Text(state.chapterLabel)
                        Spacer()
                        ChapterTimeLeft(state: state)
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Ka.inkMuted)
                }
            }
            ControlsRow(state: state, showSleep: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Pieces

struct CoverView: View {
    let file: String?
    let size: CGSize
    let radius: CGFloat

    var body: some View {
        Group {
            if let file, let url = ListenAppGroup.coverURL(named: file),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Ka.raised
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: size.width * 0.42, weight: .semibold))
                        .foregroundStyle(Ka.accent)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Ka.track)
                Capsule().fill(Ka.accent)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityValue(Text("\(Int((value * 100).rounded())) %"))
    }
}

@available(iOS 16.2, *)
struct ChapterTimeLeft: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        if state.isPlaying, let end = state.chapterEndsAt, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 60, alignment: .trailing)
        } else {
            Text(formatDuration(state.chapterRemainingSec))
        }
    }
}

@available(iOS 16.2, *)
struct SpeedChip: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        let label = Text(state.speedLabel)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(Ka.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Ka.raised))
        if #available(iOS 17.0, *) {
            Button(intent: ListenCycleSpeedIntent()) { label }
                .buttonStyle(.plain)
        } else {
            label
        }
    }
}

/// The sleep countdown (or chapter-end marker) for the island's trailing
/// side.
@available(iOS 16.2, *)
struct TimeLeftBadge: View {
    let state: ListenActivityAttributes.ContentState
    let compact: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: state.sleepMode == "off" ? "book" : "moon.fill")
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .foregroundStyle(state.sleepMode == "off" ? Ka.inkMuted : Ka.accent)
            SleepOrChapterCountdown(state: state)
                .font(.system(size: compact ? 12 : 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(Ka.ink)
        }
    }
}

/// Live countdown: the sleep timer when one is set, else the chapter.
@available(iOS 16.2, *)
struct SleepOrChapterCountdown: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        if state.sleepMode == "countdown", let end = state.sleepEndsAt, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 52)
        } else if state.sleepMode == "endOfChapter" || state.sleepMode == "off" {
            ChapterTimeLeft(state: state)
        } else {
            Text("0:00")
        }
    }
}

@available(iOS 16.2, *)
struct CompactTrailing: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        if state.sleepMode == "countdown", let end = state.sleepEndsAt, end > Date() {
            Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Ka.accent)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 44)
        } else {
            Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Ka.accent)
        }
    }
}

@available(iOS 16.2, *)
struct MinimalView: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        ZStack {
            Circle().stroke(Ka.track, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: min(max(state.chapterProgress, 0.02), 1))
                .stroke(Ka.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: state.sleepMode == "off" ? "book.fill" : "moon.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Ka.ink)
        }
        .padding(2)
    }
}

/// Sleep −/time/+ on the left, transport on the right.
@available(iOS 16.2, *)
struct ControlsRow: View {
    let state: ListenActivityAttributes.ContentState
    let showSleep: Bool

    var body: some View {
        HStack(spacing: 0) {
            if showSleep {
                SleepEditor(state: state)
            }
            Spacer(minLength: 8)
            if #available(iOS 17.0, *) {
                HStack(spacing: 6) {
                    RoundIntentButton(intent: ListenSkipIntent(forward: false), symbol: "gobackward.15", size: 38, prominent: false)
                    RoundIntentButton(intent: ListenTogglePlaybackIntent(), symbol: state.isPlaying ? "pause.fill" : "play.fill", size: 44, prominent: true)
                    RoundIntentButton(intent: ListenSkipIntent(forward: true), symbol: "goforward.15", size: 38, prominent: false)
                }
            } else {
                Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                    .foregroundStyle(Ka.accent)
            }
        }
    }
}

@available(iOS 16.2, *)
struct SleepEditor: View {
    let state: ListenActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 6) {
            if #available(iOS 17.0, *), state.richControls {
                RoundIntentButton(intent: ListenSleepAdjustIntent(add: false), symbol: "minus", size: 30, prominent: false)
                    .opacity(state.sleepMode == "off" ? 0.35 : 1)
                    .disabled(state.sleepMode == "off")
            }
            VStack(alignment: .center, spacing: 0) {
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(state.sleepMode == "off" ? Ka.inkMuted : Ka.accent)
                    if state.sleepMode == "countdown", let end = state.sleepEndsAt, end > Date() {
                        Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Ka.ink)
                            .frame(maxWidth: 46)
                    } else if state.sleepMode == "endOfChapter" {
                        Image(systemName: "text.badge.checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Ka.ink)
                    } else {
                        Text("–")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Ka.inkMuted)
                    }
                }
                Text(state.sleepLabel)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Ka.inkMuted)
                    .lineLimit(1)
                    .frame(maxWidth: 96)
            }
            if #available(iOS 17.0, *), state.richControls {
                RoundIntentButton(intent: ListenSleepAdjustIntent(add: true), symbol: "plus", size: 30, prominent: false)
            }
        }
    }
}

@available(iOS 17.0, *)
struct RoundIntentButton<I: AppIntent>: View {
    let intent: I
    let symbol: String
    let size: CGFloat
    let prominent: Bool

    var body: some View {
        Button(intent: intent) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.40, weight: .bold))
                .foregroundStyle(prominent ? Color.white : Ka.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(prominent ? Ka.accent : Ka.raised))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

func formatDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded()))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%d:%02d", m, s)
}
