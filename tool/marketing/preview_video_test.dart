// ignore_for_file: invalid_use_of_visible_for_testing_member
// App Store preview videos, rendered frame by frame from the real app
// widgets (30 fps), driven by real taps. tool/marketing/make_videos.sh turns
// the frames into H.264/AAC .mp4 files.
//
//   MKT_VIDEOS=kachaow_iphone_en flutter test tool/marketing/preview_video_test.dart
//
// Output: build/marketing/video/<name>/f00000.png … plus, for the Listen
// video, utterances.json (what the narrator spoke and when) so the narration
// track can be synthesised with the system voice and laid under the frames.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/home_tab.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/goals/celebration_screen.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

import 'frame.dart';
import 'marketing_kit.dart';
import 'scenes.dart';

/// Portrait iPhone preview: 443×960 pt @2 = 886×1920.
const previewPhone = Device(
  name: 'preview_iphone',
  screen: Size(443, 960),
  safe: EdgeInsets.only(top: 59, bottom: 34),
  screenScale: 2,
  canvas: Size(443, 960),
  canvasScale: 2,
  kind: DeviceKind.iphone,
);

/// Portrait iPad preview: an 834×1112 pt iPad @1200/834 = 1200×1600.
const previewPad = Device(
  name: 'preview_ipad',
  screen: Size(834, 1112),
  safe: EdgeInsets.only(top: 24, bottom: 20),
  screenScale: 1200 / 834,
  canvas: Size(834, 1112),
  canvasScale: 1200 / 834,
  kind: DeviceKind.ipad,
);

class Recorder {
  Recorder(this.tester, this.dir, this.scale) {
    final d = Directory(dir);
    if (d.existsSync()) d.deleteSync(recursive: true);
    d.createSync(recursive: true);
    now = 0;
  }
  final WidgetTester tester;
  final String dir;
  final double scale;
  int frames = 0;

  /// Seconds of video recorded so far.
  static double now = 0;

  Future<void> hold(double seconds) async {
    final n = (seconds * 30).round();
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(microseconds: 33333));
      frames++;
      now = frames / 30;
      await _capture();
    }
  }

  Future<void> _capture() async {
    final name = '$dir/f${frames.toString().padLeft(5, '0')}.png';
    await tester.runAsync(() async {
      final b =
          shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await b.toImage(pixelRatio: scale);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(name).writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }
}

/// Status bar + a caption pill over the real app.
class PreviewOverlay extends StatelessWidget {
  const PreviewOverlay({
    super.key,
    required this.device,
    required this.caption,
    required this.dark,
    this.locale = 'en',
    this.captionTop,
  });
  final String locale;

  /// Where the caption pill sits (null: just under the status bar).
  final ValueNotifier<double?>? captionTop;
  final Device device;
  final ValueNotifier<String?> caption;
  final ValueNotifier<bool> dark;

  @override
  Widget build(BuildContext context) {
    final pad = device.kind == DeviceKind.ipad;
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: device.safe.top,
            child: ValueListenableBuilder<bool>(
              valueListenable: dark,
              builder: (context, d, _) => CustomPaint(
                painter: StatusBarPainter(
                  kind: device.kind,
                  k: 1,
                  color: d ? Colors.white : Colors.black,
                  cutout: false,
                  locale: locale,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<double?>(
            valueListenable: captionTop ?? ValueNotifier<double?>(null),
            builder: (context, top, child) => Positioned(
              left: 0,
              right: 0,
              top: top ?? device.safe.top + (pad ? 56 : 40),
              child: child!,
            ),
            child: ValueListenableBuilder<String?>(
              valueListenable: caption,
              builder: (context, text, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: text == null
                    ? const SizedBox(key: ValueKey('none'), height: 1)
                    : Center(
                        key: ValueKey(text),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: pad ? 26 : 18,
                            vertical: pad ? 13 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: kAccent,
                            borderRadius: BorderRadius.circular(40),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.3),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Text(
                            text,
                            style: TextStyle(
                              fontFamily: kUiFamily,
                              fontSize: pad ? 24 : 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A stand-in speech backend for the Listen video: the real narrator and
/// UI drive it. Each utterance is spoken by the macOS system voice (the
/// same Apple voice the free tier uses on iOS) into a clip right away, the
/// word highlight is paced over that clip's real length, and what was said
/// when is logged so make_videos.sh can lay the clips under the frames.
class TimedSpeechEngine implements SpeechEngine {
  TimedSpeechEngine(this.locale);
  final String locale;
  final log = <Map<String, Object?>>[];
  final _finish = StreamController<int?>.broadcast();
  final _words = StreamController<TtsWordBoundary>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _timers = <Timer>[];

  static String key(String text, double rate) =>
      '${(rate * 350).round()}|$text';

  /// Must match narration.py's clip_path().
  static String clipPath(String locale, String key) {
    final h = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    return 'build/marketing/video/tts/$locale/$h.aiff';
  }

  double _clip(String k, String text, int wpm) {
    final path = clipPath(locale, k);
    if (!File(path).existsSync()) {
      File(path).parent.createSync(recursive: true);
      Process.runSync('say', [
        '-v',
        locale == 'tr' ? 'Yelda' : 'Samantha',
        '-r',
        '$wpm',
        '-o',
        path,
        text,
      ]);
    }
    final probe = Process.runSync('/opt/homebrew/bin/ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'format=duration',
      '-of',
      'default=nw=1:nk=1',
      path,
    ]);
    return double.parse((probe.stdout as String).trim());
  }

  @override
  Stream<int?> get onFinish => _finish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => _words.stream;
  @override
  Stream<String> get onError => _errors.stream;
  @override
  Future<void> prepare(String locale) async {}

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    final k = key(text, rate);
    final wpm = rate * 350;
    final words = RegExp(r'\S+').allMatches(text).toList();
    final dur = _clip(k, text, wpm.round());
    log.add({
      'key': k,
      'text': text,
      'wpm': wpm.round(),
      'start': Recorder.now,
    });
    final total = text.length.clamp(1, 1 << 30);
    // Speech fills ~92% of the clip (leading/trailing silence).
    for (final m in words) {
      final t = dur * 0.04 + dur * 0.9 * (m.start / total);
      _timers.add(
        Timer(Duration(milliseconds: (t * 1000).round()), () {
          _words.add(
            TtsWordBoundary(
              start: m.start,
              end: m.end,
              text: text,
              requestId: requestId,
            ),
          );
        }),
      );
    }
    _timers.add(
      Timer(Duration(milliseconds: (dur * 1000).round()), () {
        log.last['end'] = Recorder.now;
        _finish.add(requestId);
      }),
    );
    return true;
  }

  @override
  Future<void> stop() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    if (log.isNotEmpty && !log.last.containsKey('end')) {
      log.last['end'] = Recorder.now;
      log.last['stopped'] = true;
    }
  }
}

class Video {
  const Video(this.name, this.device, this.locale, this.run);
  final String name;
  final Device device;
  final String locale;
  final Future<void> Function(WidgetTester, Video) run;
}

Future<void> _tapPlay(WidgetTester tester) async {
  await tester.tap(find.byType(ReaderPlayButton).first);
}

/// Ka-Chaow in action, then Guided.
Future<void> _kachaow(WidgetTester tester, Video v) async {
  final tr = v.locale == 'tr';
  final cap = ValueNotifier<String?>(null);
  final dark = ValueNotifier(true);
  final l10n = await AppLocalizations.delegate.load(Locale(v.locale));
  final c = Content(v.locale);
  await bootApp(
    tester,
    device: v.device,
    locale: v.locale,
    theme: KaThemeId.obsidian,
    tweak: mode(ReaderMode.kaChaow, wpm: 350),
    at: (t) => chapterAt(c, t) + 1,
    overlay: PreviewOverlay(
      device: v.device,
      caption: cap,
      dark: dark,
      locale: v.locale,
    ),
    home: (book) => ReaderScreen(book: book),
  );
  final r = Recorder(
    tester,
    'build/marketing/video/${v.name}',
    v.device.screenScale,
  );
  cap.value = tr ? 'Her seferinde tek kelime' : 'One word at a time';
  await r.hold(1.6);
  await _tapPlay(tester);
  await r.hold(4.4);
  cap.value = tr ? 'Gözlerin sabit kalır' : 'Your eyes stay still';
  await r.hold(3.0);
  // A tap pauses and brings the controls back.
  await tester.tapAt(centre(v.device));
  await r.hold(0.8);
  cap.value = tr ? 'Hızı sen belirle' : 'You set the pace';
  for (var i = 0; i < 4; i++) {
    await tester.tap(find.byTooltip(l10n.rc2Faster));
    await r.hold(0.35);
  }
  await _tapPlay(tester);
  await r.hold(3.0);
  await tester.tapAt(centre(v.device));
  await r.hold(0.6);
  cap.value = tr ? 'Ya da Rehberli moda geç' : 'Or let Guided mode lead';
  await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
  await r.hold(1.1);
  await tester.tap(find.text(l10n.readingModeBook).last);
  await r.hold(1.0);
  // Clear the caption so it doesn't sit on the page text.
  cap.value = null;
  await _tapPlay(tester);
  await r.hold(5.0);
  cap.value = null;
  await r.hold(0.6);
}

/// The Listen mode with narration.
Future<void> _listen(WidgetTester tester, Video v) async {
  final tr = v.locale == 'tr';
  final cap = ValueNotifier<String?>(null);
  final dark = ValueNotifier(true);
  final l10n = await AppLocalizations.delegate.load(Locale(v.locale));
  final c = Content(v.locale);
  final engine = TimedSpeechEngine(v.locale);
  // In the empty band between the spoken sentence and the controls.
  final captionTop = ValueNotifier<double?>(v.device.screen.height * 0.6);
  await bootApp(
    tester,
    device: v.device,
    locale: v.locale,
    theme: KaThemeId.obsidian,
    tweak: mode(ReaderMode.audio, wpm: 175),
    at: (t) => chapterAt(c, t),
    overlay: PreviewOverlay(
      device: v.device,
      caption: cap,
      dark: dark,
      locale: v.locale,
      captionTop: captionTop,
    ),
    overrides: [narrationEngineProvider.overrideWithValue(engine)],
    home: (book) => ReaderScreen(book: book),
  );
  final r = Recorder(
    tester,
    'build/marketing/video/${v.name}',
    v.device.screenScale,
  );
  cap.value = tr ? 'Dinlerken metni de takip et' : 'Listen with the words lit';
  await r.hold(1.0);
  await _tapPlay(tester);
  await r.hold(8.0);
  cap.value = tr ? 'Hızı anında ayarla' : 'Change the speed live';
  for (var i = 0; i < 2; i++) {
    await tester.tap(find.byTooltip(l10n.rc2Faster));
    await r.hold(1.2);
  }
  await r.hold(5.0);
  cap.value = tr ? 'Uykun gelince zamanlayıcıyı kur' : 'Set a sleep timer';
  captionTop.value = null; // the sheet covers the lower half
  await tester.tap(find.byTooltip(l10n.sleepTimer).first);
  await r.hold(1.8);
  await tester.tap(find.text(l10n.sleepTimerMinutes(15)).last);
  await r.hold(1.6);
  cap.value = null;
  await r.hold(0.5);
  File('build/marketing/video/${v.name}/utterances.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'locale': v.locale,
      'duration': Recorder.now,
      'utterances': engine.log,
    }),
  );
  await engine.stop();
}

/// Library → stats → goal celebration.
Future<void> _goals(WidgetTester tester, Video v) async {
  final tr = v.locale == 'tr';
  final cap = ValueNotifier<String?>(null);
  final dark = ValueNotifier(false);
  // Above the tab bar on the library/stats; top on the celebration.
  final captionTop = ValueNotifier<double?>(
    v.device.screen.height - v.device.safe.bottom - 140,
  );
  final l10n = await AppLocalizations.delegate.load(Locale(v.locale));
  final container = await bootApp(
    tester,
    device: v.device,
    locale: v.locale,
    theme: KaThemeId.atelier,
    shelf: true,
    todayMinutes: 24,
    overlay: PreviewOverlay(
      device: v.device,
      caption: cap,
      dark: dark,
      locale: v.locale,
      captionTop: captionTop,
    ),
    home: (_) => const HomeShell(),
  );
  final r = Recorder(
    tester,
    'build/marketing/video/${v.name}',
    v.device.screenScale,
  );
  cap.value = tr ? 'Tüm kitapların tek yerde' : 'All your books in one place';
  await r.hold(1.5);
  await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -360));
  await r.hold(2.0);
  await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 360));
  await r.hold(1.0);
  cap.value = tr ? 'Her okuma gününü gör' : 'See every reading day';
  container.read(homeTabProvider.notifier).select(HomeTab.stats);
  await r.hold(3.2);
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -280));
  await r.hold(2.4);
  cap.value = tr ? 'Hedefini tuttur, kutla' : 'Hit your goal. Celebrate.';
  dark.value = true;
  captionTop.value = null;
  Navigator.of(
    tester.element(find.byType(HomeShell)),
    rootNavigator: true,
  ).push(
    MaterialPageRoute<void>(
      builder: (_) => Theme(
        data: buildThemeData(KaTheme.obsidian),
        child: CelebrationScreen(celebration: goalCelebration(v.locale)),
      ),
    ),
  );
  await r.hold(5.5);
  cap.value = null;
  await r.hold(0.8);
  expect(l10n, isNotNull);
}

final videos = [
  for (final l in ['en', 'tr']) ...[
    Video('kachaow_iphone_$l', previewPhone, l, _kachaow),
    Video('kachaow_ipad_$l', previewPad, l, _kachaow),
    Video('listen_iphone_$l', previewPhone, l, _listen),
    Video('goals_iphone_$l', previewPhone, l, _goals),
  ],
];

void main() {
  setUpAll(loadFonts);
  final only = Platform.environment['MKT_VIDEOS']?.split(',');
  for (final v in videos) {
    if (only != null && !only.contains(v.name)) continue;
    testWidgets(v.name, (tester) async {
      await v.run(tester, v);
      expect(Recorder.now, greaterThan(15));
      expect(Recorder.now, lessThan(30));
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
