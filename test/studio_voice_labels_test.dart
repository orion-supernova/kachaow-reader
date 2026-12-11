import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/studio_voice_labels.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';

ElevenLabsVoice _voice(
  String id,
  String name, {
  String? accent,
  String? gender,
  String? description,
}) => ElevenLabsVoice.fromJson({
  'voice_id': id,
  'name': name,
  'labels': {'accent': ?accent, 'gender': ?gender, 'description': ?description},
});

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final tr = lookupAppLocalizations(const Locale('tr'));

  group('display name', () {
    test('drops the vendor tagline', () {
      expect(
        studioVoiceDisplayName('George - Warm, Captivating Storyteller'),
        'George',
      );
      expect(
        studioVoiceDisplayName('Alice – Clear, Engaging Educator'),
        'Alice',
      );
      expect(studioVoiceDisplayName('  Liam  '), 'Liam');
      expect(studioVoiceDisplayName('Mary-Jane'), 'Mary-Jane');
    });

    test('keeps the tail for English fallbacks', () {
      expect(
        studioVoiceNameTail('George - Warm, Captivating Storyteller'),
        'Warm, Captivating Storyteller',
      );
      expect(studioVoiceNameTail('Liam'), isNull);
    });
  });

  group('the founder\'s example: George', () {
    final george = _voice(
      'JBFqnCBsd6RMkjVDRZzb',
      'George - Warm, Captivating Storyteller',
      accent: 'british',
      gender: 'male',
      description: 'warm',
    );

    test('Turkish', () {
      expect(studioVoiceTraits(george, tr), 'İngiliz aksanı · Erkek');
      expect(
        studioVoiceSubtitle(george, tr),
        'Sıcak bir hikâye anlatıcısı · İngiliz aksanı · Erkek',
      );
    });

    test('English', () {
      expect(studioVoiceTraits(george, en), 'British · Male');
      expect(
        studioVoiceSubtitle(george, en),
        'Warm storyteller · British · Male',
      );
    });
  });

  group('fallbacks', () {
    test('an unknown voice maps known keywords', () {
      final v = _voice('new', 'Nova - Calm narrator', gender: 'female');
      expect(studioVoiceStyle(v), StudioVoiceStyle.warmStoryteller);
      expect(studioVoiceTraits(v, tr), 'Kadın');
    });

    test('unknown wording: English shows it, Turkish leaves it out', () {
      final v = _voice(
        'new',
        'Zed - Quirky Robot',
        accent: 'martian',
        gender: 'robot',
      );
      expect(studioVoiceSubtitle(v, en), 'Quirky Robot · Martian');
      expect(studioVoiceSubtitle(v, tr), isNull);
    });

    test('accent and gender keys tolerate variants', () {
      expect(studioAccentKey('British'), 'british');
      expect(studioAccentKey('american (southern)'), 'american');
      expect(studioAccentKey('australian'), 'australian');
      expect(studioAccentKey(null), isNull);
      expect(studioGenderKey('Female'), 'female');
      expect(studioGenderKey('male'), 'male');
      expect(studioGenderKey('non-binary'), 'neutral');
    });

    test('every curated voice has a translated description', () {
      for (final id in kStudioVoiceStyles.keys) {
        final v = _voice(id, 'X');
        expect(studioVoiceDescription(v, tr), isNotEmpty);
        expect(studioVoiceDescription(v, en), isNotEmpty);
      }
    });
  });
}
