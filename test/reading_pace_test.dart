import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/page_numbers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements ReadingPaceStore {
  final Map<String, PaceSnapshot> saved = {};
  int writes = 0;

  @override
  PaceSnapshot? read(String mode) => saved[mode];

  @override
  void write(String mode, PaceSnapshot pace) {
    writes++;
    saved[mode] = pace;
  }
}

void main() {
  final day = DateTime(2026, 7, 11);

  void readPages(ReadingPace p, {required int wpm, int pages = 1}) {
    for (var i = 0; i < pages; i++) {
      // 30 s per page.
      p.observe(words: wpm ~/ 2, dwell: const Duration(seconds: 30));
    }
  }

  test('a learnt pace carries over to the next session', () {
    final store = _MemoryStore();
    final first = ReadingPace(store: store, now: () => day);
    readPages(first, wpm: 320, pages: 12);
    expect(first.wpm, greaterThan(300));
    first.dispose();

    final second = ReadingPace(store: store, now: () => day);
    addTearDown(second.dispose);
    expect(second.restored, isTrue);
    expect(second.wpm, closeTo(first.wpm, 0.001));
    expect(second.samples, first.samples);
    // The lifetime-average seed no longer overrides what was learnt.
    second.seed(200);
    expect(second.wpm, closeTo(first.wpm, 0.001));
  });

  test('too few samples are not saved or trusted', () {
    final store = _MemoryStore();
    final p = ReadingPace(store: store, now: () => day);
    addTearDown(p.dispose);
    readPages(p, wpm: 300, pages: ReadingPace.minTrustedSamples - 1);
    expect(store.writes, 0);
    readPages(p, wpm: 300);
    expect(store.writes, 1);

    store.saved['read'] = PaceSnapshot(wpm: 500, samples: 1, updatedAt: day);
    final fresh = ReadingPace(store: store, now: () => day);
    addTearDown(fresh.dispose);
    expect(fresh.restored, isFalse);
    expect(fresh.wpm, kTypicalReadingWpm);
  });

  test('an established pace moves slowly and ignores skims', () {
    final store = _MemoryStore();
    final p = ReadingPace(store: store, now: () => day);
    addTearDown(p.dispose);
    readPages(p, wpm: 250, pages: 40);
    final settled = p.wpm;
    expect(settled, closeTo(250, 5));

    // A skim (4× the pace) is dropped entirely.
    p.observe(words: 500, dwell: const Duration(seconds: 30));
    expect(p.wpm, settled);

    // One slow-but-plausible page nudges it, gently.
    readPages(p, wpm: 150);
    expect(p.wpm, lessThan(settled));
    expect(settled - p.wpm, lessThan(10));
  });

  test('stays within bounds', () {
    final store = _MemoryStore();
    store.saved['read'] = PaceSnapshot(wpm: 5000, samples: 50, updatedAt: day);
    final p = ReadingPace(store: store, now: () => day);
    addTearDown(p.dispose);
    expect(p.wpm, kMaxLearntWpm);
  });

  test('a stale pace re-learns quickly', () {
    final store = _MemoryStore();
    store.saved['read'] = PaceSnapshot(
      wpm: 200,
      samples: 300,
      updatedAt: day.subtract(const Duration(days: 120)),
    );
    final p = ReadingPace(store: store, now: () => day);
    addTearDown(p.dispose);
    expect(p.wpm, 200);
    expect(p.samples, ReadingPace.minTrustedSamples);
    readPages(p, wpm: 300, pages: 3);
    expect(p.wpm, greaterThan(240));
  });

  test('paces are kept per mode', () {
    final store = _MemoryStore();
    final read = ReadingPace(store: store, now: () => day);
    final other = ReadingPace(store: store, mode: 'guide', now: () => day);
    addTearDown(read.dispose);
    addTearDown(other.dispose);
    readPages(read, wpm: 320, pages: 6);
    readPages(other, wpm: 180, pages: 6);
    expect(store.saved['read']!.wpm, greaterThan(280));
    expect(store.saved['guide']!.wpm, lessThan(220));
  });

  test('SharedPreferences store round-trips and shrugs off junk', () async {
    SharedPreferences.setMockInitialValues({
      PrefsReadingPaceStore.keyFor('broken'): 'nope',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = PrefsReadingPaceStore(prefs);
    store.write(
      'read',
      PaceSnapshot(wpm: 271.5, samples: 9, updatedAt: day),
    );
    final back = PrefsReadingPaceStore(prefs).read('read');
    expect(back?.wpm, 271.5);
    expect(back?.samples, 9);
    expect(back?.updatedAt, day);
    expect(store.read('broken'), isNull);
    expect(store.read('missing'), isNull);
  });

  test('without a store nothing persists (the default in tests)', () {
    expect(ReadingPace.defaultStore, isNull);
    final p = ReadingPace();
    addTearDown(p.dispose);
    expect(p.restored, isFalse);
  });
}
