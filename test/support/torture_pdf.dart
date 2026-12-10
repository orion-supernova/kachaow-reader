import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:kachaow_reader/ingestion/extractors/pdf_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Builds PDFs with text at exact positions, fonts and sizes — torture
/// layouts for the PDF import path. Pages have zero margins, so the
/// coordinates given are page coordinates (points, top-left origin).
class TorturePdf {
  TorturePdf() {
    doc.pageSettings.margins.all = 0;
  }

  final PdfDocument doc = PdfDocument();
  final Map<String, PdfFont> _fonts = {};

  /// Adds a page; [size] defaults to A5-ish 420×595 (book page).
  TorturePage page({Size size = const Size(420, 595)}) {
    final section = doc.sections!.add();
    section.pageSettings.margins.all = 0;
    section.pageSettings.size = size;
    if (size.width > size.height) {
      section.pageSettings.orientation = PdfPageOrientation.landscape;
    }
    return TorturePage(this, section.pages.add());
  }

  PdfFont font(
    double size, {
    bool bold = false,
    bool italic = false,
    PdfFontFamily family = PdfFontFamily.timesRoman,
  }) {
    final key = '$size|$bold|$italic|$family';
    return _fonts.putIfAbsent(key, () {
      final styles = <PdfFontStyle>[
        if (bold) PdfFontStyle.bold,
        if (italic) PdfFontStyle.italic,
      ];
      return PdfStandardFont(
        family,
        size,
        multiStyle: styles.isEmpty ? null : styles,
      );
    });
  }

  /// A TrueType font from the app's assets, for text outside WinAnsi
  /// (Turkish letters).
  PdfFont trueType(double size) {
    final key = 'ttf|$size';
    return _fonts.putIfAbsent(
      key,
      () => PdfTrueTypeFont(
        File('assets/fonts/Literata.ttf').readAsBytesSync(),
        size,
      ),
    );
  }

  Future<Uint8List> save() async {
    final bytes = Uint8List.fromList(await doc.save());
    doc.dispose();
    return bytes;
  }
}

class TorturePage {
  TorturePage(this.pdf, this.page);

  final TorturePdf pdf;
  final PdfPage page;

  double get width => page.getClientSize().width;
  double get height => page.getClientSize().height;

  /// Draws [text] with its top-left at (x, y), no wrapping.
  void text(
    String text,
    double x,
    double y, {
    double size = 11,
    bool bold = false,
    bool italic = false,
    PdfFont? font,
  }) {
    page.graphics.drawString(
      text,
      font ?? pdf.font(size, bold: bold, italic: italic),
      bounds: Rect.fromLTWH(x, y, 0, 0),
    );
  }

  /// Draws [lines] one under another from y, [leading] apart.
  double lines(
    List<String> lines,
    double x,
    double y, {
    double size = 11,
    double? leading,
    bool italic = false,
    List<double>? xs,
  }) {
    final step = leading ?? size * 1.3;
    for (var i = 0; i < lines.length; i++) {
      text(lines[i], xs?[i] ?? x, y + i * step, size: size, italic: italic);
    }
    return y + lines.length * step;
  }

  /// Word-wraps [text] into lines of at most [width] points and draws
  /// them (first line indented by [indent]). Returns the y below the last
  /// line. [firstLineOffset] narrows the first [besideLines] lines (text
  /// wrapped beside a drop cap).
  double paragraph(
    String text,
    double x,
    double y,
    double width, {
    double indent = 0,
    double size = 11,
    double? leading,
    int besideLines = 0,
    double besideOffset = 0,
  }) {
    final font = pdf.font(size);
    final step = leading ?? size * 1.3;
    final words = text.split(' ');
    var line = <String>[];
    var row = 0;
    double lineX() =>
        x + (row == 0 ? indent : 0) + (row < besideLines ? besideOffset : 0);
    double lineWidth() => width - (lineX() - x);
    void emit() {
      this.text(line.join(' '), lineX(), y + row * step, size: size);
      row++;
      line = [];
    }

    for (final w in words) {
      final candidate = [...line, w].join(' ');
      if (line.isNotEmpty && font.measureString(candidate).width > lineWidth()) {
        emit();
      }
      line.add(w);
    }
    if (line.isNotEmpty) emit();
    return y + row * step;
  }

  /// Splits [text] into lines that fit [width] (the first [indent]ed).
  List<String> wrap(String text, double width, {double indent = 0, double size = 11}) {
    final font = pdf.font(size);
    final out = <String>[];
    var line = <String>[];
    for (final w in text.split(' ')) {
      final avail = width - (out.isEmpty ? indent : 0);
      final candidate = [...line, w].join(' ');
      if (line.isNotEmpty && font.measureString(candidate).width > avail) {
        out.add(line.join(' '));
        line = [];
      }
      line.add(w);
    }
    if (line.isNotEmpty) out.add(line.join(' '));
    return out;
  }

  /// Draws [text] centred horizontally between [left] and [right].
  void centered(
    String text,
    double y, {
    double size = 11,
    bool bold = false,
    double left = 0,
    double? right,
  }) {
    final font = pdf.font(size, bold: bold);
    final w = font.measureString(text).width;
    final r = right ?? width;
    this.text(text, left + (r - left - w) / 2, y, size: size, bold: bold);
  }

  /// Draws [text] rotated by [angle] degrees around (x, y).
  void rotated(String text, double x, double y, double angle, {double size = 11}) {
    final g = page.graphics;
    g.save();
    g.translateTransform(x, y);
    g.rotateTransform(angle);
    g.drawString(text, pdf.font(size), bounds: const Rect.fromLTWH(0, 0, 0, 0));
    g.restore();
  }

  double measure(String text, {double size = 11, bool bold = false}) =>
      pdf.font(size, bold: bold).measureString(text).width;
}

/// A small frequency list good enough for dehyphenation/drop-cap checks.
const String kTortureFrequency = '''
the
of
and
a
to
in
is
it
that
he
she
was
for
on
are
with
as
his
her
they
at
be
this
have
from
or
one
had
by
word
but
not
what
all
were
we
when
your
can
said
there
use
an
each
which
do
how
their
if
will
up
other
about
out
many
then
them
these
so
some
would
make
like
him
into
time
has
look
two
more
write
go
see
number
no
way
could
people
my
than
first
water
been
call
who
oil
its
now
find
long
down
day
did
get
come
made
may
part
end
quick
brown
fox
small
dog
once
upon
night
dark
rain
house
understand
together
river
sea
''';

/// Runs the full PDF pipeline (no OCR/fallback) and returns the result.
Future<IngestionResult> ingestTorture(Uint8List bytes) => runIngestionPipeline(
  extractor: const PdfExtractor(),
  format: 'pdf',
  fileName: 'torture.pdf',
  bytes: bytes,
  frequencyText: kTortureFrequency,
);

/// Paragraphs reconstructed from tokens: text plus structure, so tests
/// can assert exact paragraph texts, kinds, levels and flags.
class Para {
  Para(this.text, this.flags);

  final String text;
  final int flags;

  bool get isHeading => flags & TokenFlags.heading != 0;
  int get level {
    final l = (flags & TokenFlags.headingLevelMask) >> TokenFlags.headingLevelShift;
    return l == 0 ? 1 : l;
  }

  bool get quote => flags & TokenFlags.blockquote != 0;
  bool get centered => flags & TokenFlags.centered != 0;
  bool get breakBefore => flags & TokenFlags.sectionBreakBefore != 0;

  @override
  String toString() =>
      '${isHeading ? 'H$level ' : ''}${quote ? '[q] ' : ''}'
      '${centered ? '[c] ' : ''}${breakBefore ? '[*] ' : ''}$text';
}

List<Para> paragraphsOf(List<Token> tokens) {
  final out = <Para>[];
  StringBuffer? buf;
  var flags = 0;
  for (final t in tokens) {
    if (t.isParagraphStart) {
      if (buf != null) out.add(Para(buf.toString(), flags));
      buf = StringBuffer(t.text);
      flags = t.flags;
    } else {
      buf!.write(t.breaksLineBefore ? '\n' : ' ');
      buf.write(t.text);
    }
  }
  if (buf != null) out.add(Para(buf.toString(), flags));
  return out;
}
