import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/ask/ask_context.dart';

void main() {
  test('front and back matter titles are recognised in English and Turkish', () {
    for (final t in [
      'Acknowledgments',
      'Acknowledgements',
      'TEŞEKKÜRLER',
      'Teşekkür',
      'İçindekiler',
      'Copyright',
      'About the Author',
      'Yazar Hakkında',
      'Dedication',
      'Contents',
    ]) {
      expect(isBookMatterTitle(t), isTrue, reason: t);
    }
    for (final t in [null, 'Açılış', 'Chapter 1', 'Bölüm 3', 'The Thanksgiving']) {
      expect(isBookMatterTitle(t), isFalse, reason: '$t');
    }
  });
}
