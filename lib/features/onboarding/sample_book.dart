import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/import_service.dart';

/// The bundled sampler (five Aesop fables, public domain, retold) used by
/// onboarding's "Try a sample book". One per app language.
String sampleBookAsset(String localeCode) => localeCode == 'tr'
    ? 'assets/onboarding/sample_tr.md'
    : 'assets/onboarding/sample_en.md';

/// Loads a sample asset's bytes. Swappable in tests.
typedef SampleBytesLoader = Future<Uint8List> Function(String asset);

Future<Uint8List> _loadAsset(String asset) async {
  final text = await rootBundle.loadString(asset);
  return Uint8List.fromList(utf8.encode(text));
}

final sampleBytesLoaderProvider = Provider<SampleBytesLoader>(
  (ref) => _loadAsset,
);

/// Adds the sampler to the library through the regular import pipeline
/// (so it reads exactly like an imported book) and returns its id. A
/// sampler already in the library is reused, not imported twice.
Future<String> addSampleBook(
  Ref ref, {
  required String localeCode,
  required String title,
}) async {
  final asset = sampleBookAsset(localeCode);
  final bytes = await ref.read(sampleBytesLoaderProvider)(asset);
  final service = ref.read(importServiceProvider);
  final fileName = asset.split('/').last;
  final pending = await service.ingest(
    PickedFile(name: fileName, bytes: bytes),
  );
  final existing = await service.checkDuplicate(pending, titleOverride: title);
  if (existing != null) return existing.id;
  return service.commit(pending, titleOverride: title);
}

/// [addSampleBook] for widgets.
final addSampleBookProvider =
    Provider<
      Future<String> Function({
        required String localeCode,
        required String title,
      })
    >(
      (ref) =>
          ({required String localeCode, required String title}) =>
              addSampleBook(ref, localeCode: localeCode, title: title),
    );
