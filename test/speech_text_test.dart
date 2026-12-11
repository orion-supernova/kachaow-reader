import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/speech_text.dart';

String _say(
  String text, {
  String lang = 'en',
  SpeechTextKind kind = SpeechTextKind.prose,
}) => normalizeForSpeech(text, lang: lang, kind: kind).spoken;

/// Every spoken word maps to a real source word, in reading order.
void _expectMappingSound(String text, String lang) {
  final st = normalizeForSpeech(text, lang: lang);
  final spokenWords = RegExp(r'\S+').allMatches(st.spoken).length;
  expect(st.spokenWordCount, spokenWords, reason: text);
  var last = -1;
  for (var i = 0; i < st.spokenWordCount; i++) {
    final s = st.sourceWordOf(i);
    expect(s, greaterThanOrEqualTo(last), reason: text);
    expect(s, lessThan(st.sourceWords.length), reason: text);
    last = s;
  }
}

void main() {
  group('punctuation for the eye', () {
    test('typographic quotes are dropped, the punctuation inside kept', () {
      expect(_say('“Neden?” diye sordu.', lang: 'tr'), 'Neden? diye sordu.');
      expect(_say('«Evet» dedi.', lang: 'tr'), 'Evet dedi.');
      expect(_say('‘Quite,’ she said.'), 'Quite, she said.');
    });

    test('apostrophes inside a word stay (as a plain one)', () {
      expect(_say('Ankara’da kaldık.', lang: 'tr'), "Ankara'da kaldık.");
      expect(_say('Don’t go.'), "Don't go.");
    });

    test('a leading dialogue dash is silent', () {
      expect(_say('— Ne oldu?', lang: 'tr'), 'Ne oldu?');
      expect(_say('—Ne oldu?', lang: 'tr'), 'Ne oldu?');
      expect(_say('– Hiç iyi değil.', lang: 'tr'), 'Hiç iyi değil.');
    });

    test('a dash inside the text is a pause', () {
      expect(
        _say('Geldi — ama geç kaldı.', lang: 'tr'),
        'Geldi, ama geç kaldı.',
      );
      expect(_say('It was—I think—enough.'), 'It was, I think, enough.');
      // An ordinary hyphen is part of the word.
      expect(_say('An e-mail came.'), 'An e-mail came.');
    });

    test('ellipsis in plain ASCII', () {
      expect(_say('Bilmiyorum…', lang: 'tr'), 'Bilmiyorum...');
      expect(_say('Well.... maybe.'), 'Well... maybe.');
    });

    test('footnote markers and stray symbols are not read', () {
      expect(_say('Bu doğru¹ değil.', lang: 'tr'), 'Bu doğru değil.');
      expect(_say('As shown[12] here.'), 'As shown here.');
      expect(_say('The end* is near.'), 'The end is near.');
      expect(_say('A • B'), 'A B.');
      expect(_say('Ve [3] sonra.', lang: 'tr'), 'Ve sonra.');
    });

    test('an utterance always ends on a full stop or its own mark', () {
      expect(_say('Chapter One', kind: SpeechTextKind.heading), 'Chapter One.');
      expect(_say('Neden?'), 'Neden?');
      expect(_say('Dedi ki:', lang: 'tr'), 'Dedi ki:');
      expect(_say('Ve sonra —', lang: 'tr'), 'Ve sonra.');
    });
  });

  group('ALL CAPS', () {
    test('long all-caps words read as words', () {
      expect(_say('KARANLIK ÇÖKTÜ.', lang: 'tr'), 'Karanlık Çöktü.');
      expect(_say('SUDDENLY, SILENCE.'), 'Suddenly, Silence.');
    });

    test('Turkish dotted and dotless I survive the case change', () {
      // İ → i, I → ı (never the English mapping).
      expect(_say('İSTANBUL', lang: 'tr'), 'İstanbul.');
      expect(_say('KIRMIZI IŞIK', lang: 'tr'), 'Kırmızı Işık.');
      expect(_say("ANKARA'DA", lang: 'tr'), "Ankara'da.");
      expect(lowerFor('Iİ', 'tr'), 'ıi');
      expect(upperFor('iı', 'tr'), 'İI');
      expect(lowerFor('I', 'en'), 'i');
    });

    test('acronyms stay as they are', () {
      expect(_say('ABD ve AB.', lang: 'tr'), 'ABD ve AB.');
      expect(_say('TBMM toplandı.', lang: 'tr'), 'TBMM toplandı.');
      expect(_say('The BBC said.'), 'The BBC said.');
    });

    test('a shouted phrase reads its short words as words too', () {
      expect(
        _say('KARANLIK ODA adlı kitap', lang: 'tr'),
        'Karanlık Oda adlı kitap.',
      );
      expect(_say('THE ENDING OF IT'), 'The Ending Of It.');
      // A lone short acronym next to ordinary words stays.
      expect(_say('ABD ve BM toplandı.', lang: 'tr'), 'ABD ve BM toplandı.');
    });

    test('mixed-case words are untouched', () {
      expect(_say('McDonald lives here.'), 'McDonald lives here.');
    });
  });

  group('Roman numerals', () {
    test('in a heading they read as numbers', () {
      expect(_say('Chapter IV', kind: SpeechTextKind.heading), 'Chapter 4.');
      expect(_say('XII', kind: SpeechTextKind.heading), '12.');
      expect(
        _say('Part II: The Return', kind: SpeechTextKind.heading),
        'Part 2: The Return.',
      );
    });

    test('after a chapter word they read as numbers anywhere', () {
      expect(_say('See Chapter IX for more.'), 'See Chapter 9 for more.');
      expect(_say('Bölüm III başlıyor.', lang: 'tr'), 'Bölüm 3 başlıyor.');
    });

    test('a Turkish heading label is an ordinal', () {
      expect(
        _say('IV. Bölüm', lang: 'tr', kind: SpeechTextKind.heading),
        'Dördüncü Bölüm.',
      );
      expect(
        _say('XXI. Bölüm', lang: 'tr', kind: SpeechTextKind.heading),
        'Yirmi birinci Bölüm.',
      );
    });

    test('ordinary words that look Roman stay words', () {
      expect(_say('I did it.'), 'I did it.');
      expect(_say('I Was There', kind: SpeechTextKind.heading), 'I Was There.');
      expect(_say('Mix it.'), 'Mix it.');
      expect(_say('Civil war'), 'Civil war.');
    });

    test('romanToInt and turkishOrdinal', () {
      expect(romanToInt('MCMXCIV'), 1994);
      expect(romanToInt('IIII'), isNull);
      expect(romanToInt('ABC'), isNull);
      expect(turkishOrdinal(1), 'birinci');
      expect(turkishOrdinal(40), 'kırkıncı');
      expect(turkishOrdinal(99), 'doksan dokuzuncu');
    });
  });

  group('abbreviations', () {
    test('English', () {
      expect(_say('Dr. Watson came.'), 'Doctor Watson came.');
      expect(_say('Apples, pears, etc.'), 'Apples, pears, et cetera.');
      expect(
        _say('Some fruit, e.g. apples.'),
        'Some fruit, for example apples.',
      );
      expect(_say('Ali vs. Frazier'), 'Ali versus Frazier.');
      expect(_say('No. 5 is here.'), 'Number 5 is here.');
      expect(_say('No. thanks.'), 'No. thanks.');
    });

    test('Turkish', () {
      expect(_say('Dr. Ayşe geldi.', lang: 'tr'), 'Doktor Ayşe geldi.');
      expect(
        _say('Elma, armut vb. aldık.', lang: 'tr'),
        'Elma, armut ve benzeri aldık.',
      );
      expect(_say('Kalem, defter vs.', lang: 'tr'), 'Kalem, defter vesaire.');
      expect(_say('Bkz. ikinci bölüm.', lang: 'tr'), 'Bakınız ikinci bölüm.');
      expect(_say('Örn. bir elma.', lang: 'tr'), 'Örneğin bir elma.');
      expect(_say('Prof. Dr. Kaya', lang: 'tr'), 'Profesör Doktor Kaya.');
    });
  });

  group('numbers', () {
    test('Turkish thousands separators and the percent sign', () {
      expect(_say('1.250.000 kişi', lang: 'tr'), '1250000 kişi.');
      expect(_say('Oran %25 arttı.', lang: 'tr'), 'Oran yüzde 25 arttı.');
    });

    test('everything else is left to the voice', () {
      expect(
        _say('In 1984, 3.5 million people.'),
        'In 1984, 3.5 million people.',
      );
      expect(_say('Saat 14.30’da.', lang: 'tr'), "Saat 14.30'da.");
    });
  });

  group('offset mapping', () {
    test('expanded and dropped words map back to their source word', () {
      final st = normalizeForSpeech('— Bkz. [3] şekil¹ vb.', lang: 'tr');
      expect(st.spoken, 'Bakınız şekil ve benzeri.');
      final words = [
        for (var i = 0; i < st.spokenWordCount; i++)
          st.source.substring(
            st.sourceRangeOf(i).start,
            st.sourceRangeOf(i).end,
          ),
      ];
      expect(words, ['Bkz.', 'şekil¹', 'vb.', 'vb.']);
    });

    test('mapping stays sound on messy text', () {
      for (final (text, lang) in [
        ('“—Ne?” dedi—ve gitti… [1] SONRA* XII.', 'tr'),
        ('— — —', 'tr'),
        ('“”', 'en'),
        ('A—B—C', 'en'),
        ('Dr. No. 5 vs. Mr. X, etc.', 'en'),
        ('', 'en'),
      ]) {
        _expectMappingSound(text, lang);
      }
    });

    test('text with nothing sayable is read as is', () {
      final st = normalizeForSpeech('* * *', lang: 'en');
      expect(st.spoken, '* * *');
      expect(st.spokenWordCount, 3);
    });
  });
}
