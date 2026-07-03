import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/import_quality.dart';
import '../../models/token.dart';
import 'import_service.dart';

/// Full import interaction: pick file → progress → quality report →
/// commit or discard. Returns the new book id, or null.
Future<String?> runImportFlow(BuildContext context, WidgetRef ref) async {
  final service = ref.read(importServiceProvider);
  final messenger = ScaffoldMessenger.of(context);

  PendingImport? pending;
  try {
    final future = service.pickAndIngest();
    // Only show the blocking progress indicator once a file was chosen;
    // the picker itself resolves the future on cancel too.
    pending = await showDialog<PendingImport?>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        future.then(
          (value) {
            if (dialogContext.mounted) {
              Navigator.of(dialogContext).pop(value);
            }
          },
          onError: (Object e) {
            if (dialogContext.mounted) Navigator.of(dialogContext).pop(null);
            messenger.showSnackBar(SnackBar(content: Text('$e')));
          },
        );
        return const _ImportProgressDialog();
      },
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    return null;
  }
  if (pending == null || !context.mounted) return null;

  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QualityReportSheet(pending: pending!),
  );
  if (confirmed != true) return null;

  final id = await service.commit(pending);
  messenger.showSnackBar(
    SnackBar(content: Text('“${pending.result.title}” added to library')),
  );
  return id;
}

class _ImportProgressDialog extends StatelessWidget {
  const _ImportProgressDialog();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: ka.accent,
              ),
            ),
            const SizedBox(width: 18),
            Text('Reading & repairing…', style: ka.ui(size: 14.5)),
          ],
        ),
      ),
    );
  }
}

class _QualityReportSheet extends StatelessWidget {
  const _QualityReportSheet({required this.pending});

  final PendingImport pending;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final result = pending.result;
    final quality = result.quality;
    final sample = _sampleParagraphs(result.tokens, 2);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'IMPORT PREVIEW',
              style: ka
                  .ui(size: 11, weight: FontWeight.w600)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
            ),
            const SizedBox(height: 8),
            Text(result.title, style: ka.display(size: 22)),
            if (result.author.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                result.author,
                style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _Stat(label: 'words', value: '${quality.wordsRecovered}'),
                _Stat(
                  label: 'sentences',
                  value: '${result.book.sentenceCount}',
                ),
                _Stat(
                  label: 'paragraphs',
                  value: '${result.book.paragraphCount}',
                ),
                if (quality.totalRepairs > 0)
                  _Stat(label: 'repairs', value: '${quality.totalRepairs}'),
              ],
            ),
            if (quality.totalRepairs > 0) ...[
              const SizedBox(height: 14),
              Text(
                _repairSummary(quality),
                style: ka
                    .ui(size: 12.5)
                    .copyWith(color: ka.inkMuted, height: 1.5),
              ),
            ],
            for (final warning in quality.warnings) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: ka.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warning,
                      style: ka
                          .ui(size: 12.5)
                          .copyWith(color: ka.inkMuted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ],
            if (sample.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 180),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ka.readerCanvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ka.hairline),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    sample.join('\n\n'),
                    style: ka
                        .ui(size: 13)
                        .copyWith(color: ka.inkMuted, height: 1.6),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ka.inkMuted,
                      side: BorderSide(color: ka.hairline),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Discard'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: ka.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Add to library'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _repairSummary(ImportQuality q) {
    final parts = <String>[
      if (q.headerFooterLinesStripped > 0)
        '${q.headerFooterLinesStripped} running headers/footers removed',
      if (q.pageNumbersStripped > 0)
        '${q.pageNumbersStripped} page numbers removed',
      if (q.tocLinesStripped > 0) '${q.tocLinesStripped} TOC lines removed',
      if (q.footnoteMarkersStripped > 0)
        '${q.footnoteMarkersStripped} footnote markers stripped',
      if (q.hyphensRepaired > 0) '${q.hyphensRepaired} broken words rejoined',
      if (q.linesMerged > 0)
        '${q.linesMerged} wrapped lines merged into paragraphs',
    ];
    return parts.join(' · ');
  }

  List<String> _sampleParagraphs(List<Token> tokens, int count) {
    final paragraphs = <String>[];
    final buffer = StringBuffer();
    var currentParagraph = -1;
    for (final token in tokens) {
      if (token.paragraphIndex != currentParagraph) {
        if (buffer.isNotEmpty) {
          paragraphs.add(buffer.toString());
          if (paragraphs.length >= count) return paragraphs;
          buffer.clear();
        }
        currentParagraph = token.paragraphIndex;
      } else {
        buffer.write(' ');
      }
      buffer.write(token.text);
    }
    if (buffer.isNotEmpty && paragraphs.length < count) {
      paragraphs.add(buffer.toString());
    }
    return paragraphs;
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: ka.display(size: 17, weight: FontWeight.w600)),
          const SizedBox(height: 1),
          Text(
            label.toUpperCase(),
            style: ka
                .ui(size: 9.5, weight: FontWeight.w600)
                .copyWith(color: ka.inkFaint, letterSpacing: 1.6),
          ),
        ],
      ),
    );
  }
}
