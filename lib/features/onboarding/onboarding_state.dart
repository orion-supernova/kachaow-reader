import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';

/// Bump when the first-run flow changes enough that everyone should see
/// it again (existing users are then *offered* it, never forced).
const int kOnboardingVersion = 1;

/// SharedPreferences keys owned by onboarding.
abstract final class OnboardingKeys {
  /// The [kOnboardingVersion] the user completed (or skipped) last.
  static const completed = 'onboarding.completedVersion';

  /// The gentle "take the tour" offer to existing users was answered.
  static const offerAnswered = 'onboarding.offerAnswered';

  /// The first-run flow was started (and maybe left halfway): it resumes
  /// on the next launch even though personalisation already saved
  /// settings.
  static const started = 'onboarding.started';

  /// The settings blob key of [SettingsRepository]; its presence means
  /// the app has been used before.
  static const settingsBlob = 'app_settings';
}

/// Which parts of the flow to run.
enum OnboardingMode {
  /// First launch: everything, ending on the (skippable) paywall.
  firstRun,

  /// Settings → "Replay the tour": the welcome and the four demos.
  tour,

  /// Settings → "Redo personalisation": goal, mode, look, speed, reminder.
  personalise,
}

/// The steps, in order. Each mode runs a subset ([stepsFor]).
enum OnboardingStep {
  welcome,
  kaChaow,
  read,
  listen,
  guided,
  rhythm,
  look,
  speed,
  reminder,
  firstBook,
  paywall,
}

/// The first run is short: hello, three ways to take in a book (Speed,
/// Read, Listen) shown rather than told, the first book, and Pro. Guided
/// and the personal touches (rhythm, look, speed, reminder) stay one tap
/// away in Settings (the tour and "Make it yours").
List<OnboardingStep> stepsFor(OnboardingMode mode) => switch (mode) {
  OnboardingMode.firstRun => const [
    OnboardingStep.welcome,
    OnboardingStep.kaChaow,
    OnboardingStep.read,
    OnboardingStep.listen,
    OnboardingStep.firstBook,
    OnboardingStep.paywall,
  ],
  OnboardingMode.tour => const [
    OnboardingStep.welcome,
    OnboardingStep.kaChaow,
    OnboardingStep.read,
    OnboardingStep.listen,
    OnboardingStep.guided,
  ],
  OnboardingMode.personalise => const [
    OnboardingStep.rhythm,
    OnboardingStep.look,
    OnboardingStep.speed,
    OnboardingStep.reminder,
  ],
};

/// What the app shows at launch.
enum StartupRoute {
  /// Still deciding (one quick library query).
  pending,

  /// A new user: the onboarding flow, before the library.
  onboarding,

  /// The library.
  home,

  /// The library, with a gentle one-time offer to take the tour (an
  /// existing user who never saw this onboarding).
  homeWithOffer,
}

@immutable
class OnboardingStatus {
  const OnboardingStatus({
    required this.completed,
    required this.offerAnswered,
  });

  final bool completed;
  final bool offerAnswered;
}

/// Onboarding's persisted flags.
class OnboardingStatusNotifier extends Notifier<OnboardingStatus> {
  @override
  OnboardingStatus build() {
    final prefs = ref.read(sharedPrefsProvider);
    return OnboardingStatus(
      completed:
          (prefs.getInt(OnboardingKeys.completed) ?? 0) >= kOnboardingVersion,
      offerAnswered: prefs.getBool(OnboardingKeys.offerAnswered) ?? false,
    );
  }

  /// The first-run flow is on screen.
  Future<void> markStarted() =>
      ref.read(sharedPrefsProvider).setBool(OnboardingKeys.started, true);

  /// Marks the flow done (finished or skipped): it never shows by itself
  /// again.
  Future<void> markCompleted() async {
    await ref
        .read(sharedPrefsProvider)
        .setInt(OnboardingKeys.completed, kOnboardingVersion);
    state = OnboardingStatus(
      completed: true,
      offerAnswered: state.offerAnswered,
    );
  }

  /// The existing-user offer was taken or dismissed.
  Future<void> answerOffer() async {
    await ref
        .read(sharedPrefsProvider)
        .setBool(OnboardingKeys.offerAnswered, true);
    state = OnboardingStatus(completed: state.completed, offerAnswered: true);
  }

  /// Developer reset: the next launch is a first launch again.
  Future<void> reset() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(OnboardingKeys.completed);
    await prefs.remove(OnboardingKeys.offerAnswered);
    await prefs.remove(OnboardingKeys.started);
    state = const OnboardingStatus(completed: false, offerAnswered: false);
  }
}

final onboardingStatusProvider =
    NotifierProvider<OnboardingStatusNotifier, OnboardingStatus>(
      OnboardingStatusNotifier.new,
    );

/// Decides the launch route. Pure, so the rules are easy to test:
///
///  * completed onboarding → home;
///  * a first-run flow left halfway → onboarding again;
///  * no books and no saved settings → a new user → onboarding;
///  * otherwise an existing user → home, offered the tour once.
StartupRoute decideStartup({
  required bool completed,
  required bool offerAnswered,
  required bool hasBooks,
  required bool hasSavedSettings,
  bool inProgress = false,
}) {
  if (completed) return StartupRoute.home;
  if (inProgress) return StartupRoute.onboarding;
  if (!hasBooks && !hasSavedSettings) return StartupRoute.onboarding;
  return offerAnswered ? StartupRoute.home : StartupRoute.homeWithOffer;
}

/// Launch-time facts about this install, read once.
final startupRouteProvider = FutureProvider<StartupRoute>((ref) async {
  final status = ref.read(onboardingStatusProvider);
  if (status.completed) return StartupRoute.home;
  final prefs = ref.read(sharedPrefsProvider);
  var hasBooks = false;
  try {
    final books = await ref
        .read(libraryRepositoryProvider)
        .watchBooks()
        .first
        .timeout(const Duration(seconds: 3));
    hasBooks = books.isNotEmpty;
  } catch (_) {
    // A slow or failing database is no reason to force the flow on an
    // existing user: treat it as "has books" and just offer the tour.
    hasBooks = true;
  }
  return decideStartup(
    completed: status.completed,
    offerAnswered: status.offerAnswered,
    hasBooks: hasBooks,
    hasSavedSettings: prefs.containsKey(OnboardingKeys.settingsBlob),
    inProgress: prefs.getBool(OnboardingKeys.started) ?? false,
  );
});

/// The ways of reading each demo step shows, in order.
const _modeSteps = [
  OnboardingStep.kaChaow,
  OnboardingStep.read,
  OnboardingStep.listen,
  OnboardingStep.guided,
];

/// "Way n of total" for [step] within [steps]: counted over the demos the
/// flow actually shows, so a short first run never says "2 of 4" when it
/// shows three.
(int, int) modeOrdinal(List<OnboardingStep> steps, OnboardingStep step) {
  final shown = [
    for (final s in _modeSteps)
      if (steps.contains(s)) s,
  ];
  return (shown.indexOf(step) + 1, shown.length);
}
