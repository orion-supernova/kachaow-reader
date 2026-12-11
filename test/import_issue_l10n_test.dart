import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/constants.dart';
import 'package:kachaow_reader/features/library/format_label.dart';
import 'package:kachaow_reader/features/library/import_issue_text.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/import_quality.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final tr = lookupAppLocalizations(const Locale('tr'));

  group('every ImportIssueCode has wording', () {
    for (final code in ImportIssueCode.values) {
      if (code == ImportIssueCode.legacy) continue;
      test(code.name, () {
        for (final count in [1, 3]) {
          final issue = ImportIssue(code, count: count, detail: 'TEXt');
          final english = localizeImportIssue(en, issue);
          final turkish = localizeImportIssue(tr, issue);
          expect(english.trim(), isNotEmpty);
          expect(turkish.trim(), isNotEmpty);
          // No unrendered ICU placeholders slipped through.
          expect(english, isNot(contains('{')));
          expect(turkish, isNot(contains('{')));
          // Turkish is actually translated, not the English fallback.
          expect(turkish, isNot(english), reason: '${code.name} (TR)');
          // The English fallback for logs exists too.
          expect(issue.message.trim(), isNotEmpty);
        }
      });
    }

    test('legacy warnings (saved before codes) show verbatim', () {
      const issue = ImportIssue(ImportIssueCode.legacy, detail: 'Old text.');
      expect(localizeImportIssue(en, issue), 'Old text.');
      expect(localizeImportIssue(tr, issue), 'Old text.');
    });
  });

  test('counts pluralize in English', () {
    expect(
      localizeImportIssue(
        en,
        const ImportIssue(ImportIssueCode.pdfOcrPages, count: 1),
      ),
      startsWith('1 page was read'),
    );
    expect(
      localizeImportIssue(
        en,
        const ImportIssue(ImportIssueCode.pdfOcrPages, count: 12),
      ),
      startsWith('12 pages were read'),
    );
    expect(
      localizeImportIssue(
        tr,
        const ImportIssue(ImportIssueCode.pdfOcrPages, count: 12),
      ),
      '12 sayfa metin tanımayla okundu; ara sıra yanlış okunmuş kelimeler '
      'olabilir.',
    );
  });

  test('the specified translations are used verbatim', () {
    String t(ImportIssueCode c) => localizeImportIssue(tr, ImportIssue(c));
    expect(
      t(ImportIssueCode.pdfPassword),
      'Bu PDF parola korumalı. Parolayı kaldırıp (örneğin yeni bir PDF '
      'olarak yazdırıp) yeniden içe aktar.',
    );
    expect(
      t(ImportIssueCode.kindleDrm),
      'Bu Kindle kitabı DRM korumalı olduğu için içe aktarılamıyor.',
    );
    expect(t(ImportIssueCode.importCancelled), 'İçe aktarma iptal edildi.');
    expect(tr.impRecognizing(3, 10), 'Metin tanınıyor (sayfa 3/10)…');
    expect(en.impRecognizing(3, 10), 'Recognizing text (page 3 of 10)…');
  });

  test('English fallback messages are unchanged for logs and tests', () {
    expect(
      const ExtractionException(ImportIssueCode.kindleDrm).message,
      'This Kindle book is DRM-protected and cannot be imported.',
    );
    expect(
      const ExtractionException(
        ImportIssueCode.palmUnsupported,
        detail: 'ABCD',
      ).toString(),
      'This Palm e-book format (ABCD) is not supported.',
    );
    expect(
      const ImportIssue(ImportIssueCode.pdfGarbledPages, count: 1).message,
      contains('1 page uses a font without a text map'),
    );
  });

  test('importErrorText localizes coded errors, wraps the rest', () {
    expect(
      importErrorText(tr, const ExtractionException(ImportIssueCode.notRtf)),
      'Bu dosya geçerli bir RTF belgesi değil.',
    );
    expect(importErrorText(en, StateError('boom')), contains('boom'));
  });

  test('quality warnings round-trip, and legacy string warnings load', () {
    const quality = ImportQuality(
      pagesRecognized: 4,
      warnings: [
        ImportIssue(ImportIssueCode.pdfOcrPages, count: 4),
        ImportIssue(ImportIssueCode.pdfRecovered),
      ],
    );
    final back = ImportQuality.decode(quality.encode());
    expect(back.warnings, quality.warnings);
    expect(back.pagesRecognized, 4);

    final legacy = ImportQuality.decode(
      '{"wordsRecovered": 10, "warnings": ["Something old."]}',
    );
    expect(legacy.warnings.single.code, ImportIssueCode.legacy);
    expect(legacy.warnings.single.message, 'Something old.');
  });

  test('format labels cover every supported extension', () {
    const expected = {
      'epub': 'EPUB',
      'pdf': 'PDF',
      'docx': 'DOCX',
      'docm': 'DOCX',
      'dotx': 'DOCX',
      'dotm': 'DOCX',
      'txt': 'TXT',
      'md': 'MD',
      'markdown': 'MD',
      'html': 'HTML',
      'htm': 'HTML',
      'xhtml': 'HTML',
      'rtf': 'RTF',
      'odt': 'ODT',
      'ott': 'ODT',
      'fodt': 'ODT',
      'fb2': 'FB2',
      'fbz': 'FB2',
      'zip': 'FB2',
      'mobi': 'MOBI',
      'azw': 'AZW',
      'azw3': 'AZW3',
      'prc': 'PRC',
      'pdb': 'PDB',
    };
    for (final e in expected.entries) {
      expect(formatLabel(e.key), e.value, reason: e.key);
    }
    expect(expected.keys.toSet(), containsAll(kSupportedExtensions));
    expect(formatLabel('XYZ'), 'XYZ');
  });
}
