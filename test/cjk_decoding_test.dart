import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/html_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/rtf_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/text_decoding.dart';
import 'package:kachaow_reader/ingestion/extractors/txt_extractor.dart';

import 'helpers/ingest_harness.dart';

/// Legacy East Asian code pages: Shift_JIS/CP932, EUC-JP, GBK/GB18030,
/// Big5/CP950 and EUC-KR/CP949 — table integrity, declared decoding,
/// undeclared detection, malformed input, Latin negatives (no CJK
/// misdetection of single-byte European text), and the TXT, HTML and RTF
/// extractors end to end.
///
/// Byte strings below were produced with CPython's codecs, e.g.
/// `python3 -c "print('こんにちは'.encode('cp932').hex())"`.

const Map<String, String> _texts = {
  'jaLong':
      '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。'
      '何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。'
      '吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という'
      '人間中で一番獰悪な種族であったそうだ。',
  'zhHansLong':
      '今天晚上，很好的月光。我不见他，已是三十多年；今天见了，精神分外爽快。'
      '才知道以前的三十多年，全是发昏；然而须十分小心。不然，那赵家的狗，'
      '何以看我两眼呢？我怕得有理。',
  'zhHantLong':
      '今天晚上，很好的月光。我不見他，已是三十多年；今天見了，精神分外爽快。'
      '才知道以前的三十多年，全是發昏；然而須十分小心。不然，那趙家的狗，'
      '何以看我兩眼呢？我怕得有理。',
  'koLong':
      '죽는 날까지 하늘을 우러러 한 점 부끄럼이 없기를, 잎새에 이는 바람에도 '
      '나는 괴로워했다. 별을 노래하는 마음으로 모든 죽어 가는 것을 사랑해야지. '
      '그리고 나한테 주어진 길을 걸어가야겠다. 오늘 밤에도 별이 바람에 스치운다.',
  'jaShort': 'こんにちは、世界。',
  'zhHansShort': '你好，世界。我们走吧。',
  'zhHantShort': '請問，這是什麼東西？謝謝你。',
  'koShort': '안녕하세요. 반갑습니다.',
  'jaMixed':
      'Chapter 1: 吾輩は猫である (I Am a Cat), by Natsume Soseki, 1905.\n'
      'The novel opens: 「吾輩は猫である。名前はまだ無い。」 It is a satire.\n',
  'zhMixed':
      'Lu Xun wrote 《狂人日记》 in 1918. The first line is: 今天晚上，很好的月光。\n'
      'It was published in New Youth (新青年).\n',
  'koMixed':
      'Chapter 3: 서시 (Prelude), Yun Dong-ju, 1941.\n'
      '하늘을 우러러 한 점 부끄럼이 없기를.\n',
  'halfKana': 'ﾃｽﾄ ﾃﾞｰﾀ: ｶﾀｶﾅ と ひらがな の まじった ぶんしょう です。',
  'uhcExt': '똠방각하 꽹과리 뷁',
  'jis0212': '森鷗外の作品。',
  'gb4byte': 'GB18030：€ ¥ ß 😀 𠀀 結束。',
  'jaKatakana': 'コンピュータのソフトウェアをインストールしてください。データベースのバックアップは毎日サーバーで自動的に実行されます。',
  'zhNews': '“你吃饭了吗？”他问道。国务院新闻办公室今天上午举行新闻发布会，介绍了二〇二三年经济社会发展的主要情况。',
  'zhHantNews': '「你吃飯了嗎？」他問道。台北市政府今天上午舉行記者會，說明明年度的交通建設計畫與預算。',
  'koNews': '서울시는 오늘 오전 기자회견을 열고 2024년 교통 정책(交通政策)을 발표했다. 시민들의 반응은 대체로 긍정적이었다.',
  'necSpecial': '①②③ ㈱ №1 ⅰⅱⅲ ～ ＼',
};

const Map<String, CjkEncoding> _pyCodec = {
  'cp932': CjkEncoding.shiftJis,
  'euc_jp': CjkEncoding.eucJp,
  'gb18030': CjkEncoding.gb18030,
  'cp950': CjkEncoding.big5,
  'cp949': CjkEncoding.eucKr,
};

const Map<String, String> _hex = {
  'jaKatakana_cp932':
      '8352839383738385815b835e82cc835c8374836783458346834182f083438393'
      '83588367815b838b82b582c482ad82be82b382a281428366815b835e8378815b'
      '835882cc836f8362834e83418362837682cd968893fa8354815b836f815b82c5'
      '8ea993ae934982c98ec08d7382b382ea82dc82b78142',
  'zhNews_gb18030':
      'a1b0c4e3b3d4b7b9c1cbc2f0a3bfa1b1cbfbcecab5c0a1a3b9facef1d4bad0c2'
      'cec5b0ecb9abcad2bdf1ccecc9cfcee7bed9d0d0d0c2cec5b7a2b2bcbbe1a3ac'
      'bde9c9dcc1cbb6fea996b6fec8fdc4eabeadbcc3c9e7bbe1b7a2d5b9b5c4d6f7'
      'd2aac7e9bff6a1a3',
  'zhHantNews_cp950':
      'a175a741a659b6baa446b6dca148a176a54cb0ddb944a143a578a55fa5abac46'
      'a9b2a4b5a4d1a457a4c8c17ca6e6b04faaccb77ca141bba1a9faa9faa67eabd7'
      'aabaa5e6b371abd8b35dad70b565bb50b977bae2a143',
  'koNews_cp949':
      'bcadbfefbdc3b4c220bfc0b4c320bfc0c0fc20b1e2c0dac8b8b0dfc0bb20bfad'
      'b0ed2032303234b3e220b1b3c5eb20c1a4c3a528cedff7d7efd9f3fe29c0bb20'
      'b9dfc7a5c7dfb4d92e20bdc3b9ceb5e9c0c720b9ddc0c0c0ba20b4ebc3bcb7ce'
      '20b1e0c1a4c0fbc0ccbefab4d92e',
  'jaLong_cp932':
      '8ce1947982cd944c82c582a082e9814296bc914f82cd82dc82be96b382a28142'
      '82c782b182c590b682ea82bd82a982c682f182c68ca9939682aa82c282a982ca'
      '814289bd82c582e0949688c382a282b682df82b682df82b582bd8f8a82c5836a'
      '8383815b836a8383815b8b8382a282c482a282bd8e9682be82af82cd8b4c89af'
      '82b582c482a282e981428ce1947982cd82b182b182c58e6e82df82c4906c8ad4'
      '82c682a282a482e082cc82f08ca982bd814282b582a982e082a082c682c595b7'
      '82ad82c682bb82ea82cd8f9190b682c682a282a4906c8ad4928682c588ea94d4'
      'e0d688ab82c88eed91b082c582a082c182bd82bb82a482be8142',
  'jaLong_euc_jp':
      'b8e3c7daa4cfc7ada4c7a4a2a4eba1a3ccbec1b0a4cfa4dea4c0ccb5a4a4a1a3'
      'a4c9a4b3a4c7c0b8a4eca4bfa4aba4c8a4f3a4c8b8abc5f6a4aca4c4a4aba4cc'
      'a1a3b2bfa4c7a4e2c7f6b0c5a4a4a4b8a4e1a4b8a4e1a4b7a4bfbdeaa4c7a5cb'
      'a5e3a1bca5cba5e3a1bcb5e3a4a4a4c6a4a4a4bfbbf6a4c0a4b1a4cfb5adb2b1'
      'a4b7a4c6a4a4a4eba1a3b8e3c7daa4cfa4b3a4b3a4c7bbcfa4e1a4c6bfcdb4d6'
      'a4c8a4a4a4a6a4e2a4cea4f2b8aba4bfa1a3a4b7a4aba4e2a4a2a4c8a4c7cab9'
      'a4afa4c8a4bda4eca4cfbdf1c0b8a4c8a4a4a4a6bfcdb4d6c3e6a4c7b0ecc8d6'
      'e0d8b0ada4cabcefc2b2a4c7a4a2a4c3a4bfa4bda4a6a4c0a1a3',
  'zhHansLong_gb18030':
      'bdf1cceccdedc9cfa3acbadcbac3b5c4d4c2b9e2a1a3ced2b2bbbcfbcbfba3ac'
      'd2d1cac7c8fdcaaeb6e0c4eaa3bbbdf1ccecbcfbc1cba3acbeabc9f1b7d6cde2'
      'cbacbfeca1a3b2c5d6aab5c0d2d4c7b0b5c4c8fdcaaeb6e0c4eaa3acc8abcac7'
      'b7a2bbe8a3bbc8bbb6f8d0ebcaaeb7d6d0a1d0c4a1a3b2bbc8bba3acc4c7d5d4'
      'bcd2b5c4b9b7a3acbaced2d4bfb4ced2c1bdd1dbc4d8a3bfced2c5c2b5c3d3d0'
      'c0eda1a3',
  'zhHantLong_cp950':
      'a4b5a4d1b1dfa457a141abdca66eaabaa4eba5faa143a7daa4a3a8a3a54ca141'
      'a477ac4fa454a451a668a67ea146a4b5a4d1a8a3a446a141baebafaba4c0a57e'
      'b26ea7d6a143a47eaabeb944a548ab65aabaa454a451a668a67ea141a5feac4f'
      'b56fa9fca146b54da6d3b6b7a451a4c0a470a4dfa143a4a3b54da141a8babbaf'
      'ae61aabaaaafa141a6f3a548acdda7daa8e2b2b4a94fa148a7daa9c8b16fa6b3'
      'b27aa143',
  'koLong_cp949':
      'c1d7b4c220b3afb1eec1f620c7cfb4c3c0bb20bfecb7afb7af20c7d120c1a120'
      'baceb2f4b7b3c0cc20bef8b1e2b8a62c20c0d9bbf5bfa120c0ccb4c220b9d9b6'
      'f7bfa1b5b520b3aab4c220b1abb7cebff6c7dfb4d92e20bab0c0bb20b3ebb7a1'
      'c7cfb4c220b8b6c0bdc0b8b7ce20b8f0b5e720c1d7beee20b0a1b4c220b0cdc0'
      'bb20bbe7b6fbc7d8bedfc1f62e20b1d7b8aeb0ed20b3aac7d1c5d720c1d6beee'
      'c1f820b1e6c0bb20b0c9beeeb0a1bedfb0dab4d92e20bfc0b4c320b9e3bfa1b5'
      'b520bab0c0cc20b9d9b6f7bfa120bdbac4a1bfeeb4d92e',
  'jaShort_cp932': '82b182f182c982bf82cd814190a28a458142',
  'jaShort_euc_jp': 'a4b3a4f3a4cba4c1a4cfa1a2c0a4b3a6a1a3',
  'zhHansShort_gb18030': 'c4e3bac3a3accac0bde7a1a3ced2c3c7d7dfb0c9a1a3',
  'zhHantShort_cp950':
      'bdd0b0dda141b36fac4fa4b0bbf2aa46a6e8a148c1c2c1c2a741a143',
  'koShort_cp949': 'bec8b3e7c7cfbcbcbfe42e20b9ddb0a9bdc0b4cfb4d92e',
  'jaMixed_cp932':
      '4368617074657220313a208ce1947982cd944c82c582a082e920284920416d20'
      '6120436174292c206279204e617473756d6520536f73656b692c20313930352e'
      '0a546865206e6f76656c206f70656e733a2081758ce1947982cd944c82c582a0'
      '82e9814296bc914f82cd82dc82be96b382a28142817620497420697320612073'
      '61746972652e0a',
  'jaMixed_euc_jp':
      '4368617074657220313a20b8e3c7daa4cfc7ada4c7a4a2a4eb20284920416d20'
      '6120436174292c206279204e617473756d6520536f73656b692c20313930352e'
      '0a546865206e6f76656c206f70656e733a20a1d6b8e3c7daa4cfc7ada4c7a4a2'
      'a4eba1a3ccbec1b0a4cfa4dea4c0ccb5a4a4a1a3a1d720497420697320612073'
      '61746972652e0a',
  'zhMixed_gb18030':
      '4c752058756e2077726f746520a1b6bff1c8cbc8d5bcc7a1b720696e20313931'
      '382e20546865206669727374206c696e652069733a20bdf1cceccdedc9cfa3ac'
      'badcbac3b5c4d4c2b9e2a1a30a497420776173207075626c697368656420696e'
      '204e657720596f7574682028d0c2c7e0c4ea292e0a',
  'koMixed_cp949':
      '4368617074657220333a20bcadbdc320285072656c756465292c2059756e2044'
      '6f6e672d6a752c20313934312e0ac7cfb4c3c0bb20bfecb7afb7af20c7d120c1'
      'a120baceb2f4b7b3c0cc20bef8b1e2b8a62e0a',
  'halfKana_cp932':
      'c3bdc420c3deb0c03a20b6c0b6c52082c62082d082e782aa82c82082cc2082dc'
      '82b682c182bd2082d482f182b582e582a42082c582b78142',
  'halfKana_euc_jp':
      '8ec38ebd8ec4208ec38ede8eb08ec03a208eb68ec08eb68ec520a4c820a4d2a4'
      'e9a4aca4ca20a4ce20a4dea4b8a4c3a4bf20a4d6a4f3a4b7a4e7a4a620a4c7a4'
      'b9a1a3',
  'uhcExt_cp949': '8c63b9e6b0a2c7cf20b2d1b0fab8ae2094ee',
  'jis0212_euc_jp': 'bfb98fecbfb3b0a4cebaeec9caa1a3',
  'gb4byte_gb18030':
      '47423138303330a3baa2e320813084362081308938209439fc36209532823620'
      'bd59caf8a1a3',
  'necSpecial_cp932': '87408741874220878a2087823120eeefeef0eef120816020815f',
};

Uint8List _bytes(String key) {
  final h = _hex[key]!;
  return Uint8List.fromList([
    for (var i = 0; i < h.length; i += 2)
      int.parse(h.substring(i, i + 2), radix: 16),
  ]);
}

String _textOf(String key) => _texts[key.substring(0, key.indexOf('_'))]!;

CjkEncoding _encodingOf(String key) =>
    _pyCodec[key.substring(key.indexOf('_') + 1)]!;

/// Encodes [text] in a single-byte code page (inverse of the decoder
/// tables).
Uint8List _encode(String text, String codePage) {
  final reverse = <int, int>{};
  for (var b = 0x80; b < 0x100; b++) {
    reverse.putIfAbsent(decodeSingleByte([b], codePage).codeUnitAt(0), () => b);
  }
  return Uint8List.fromList([
    for (final u in text.codeUnits) u < 0x80 ? u : reverse[u]!,
  ]);
}

int _fnv(int h, int v) => ((h ^ v) * 0x01000193) & 0xFFFFFFFF;

/// FNV-1a over (code, code point) of every double-byte code in the grid
/// that decodes to a single BMP character — compared with the same hash
/// computed over CPython's codecs.
(int count, int hash) _gridHash(
  CjkEncoding encoding,
  Iterable<int> leads,
  Iterable<int> trails, {
  bool Function(int lead, int trail)? skip,
}) {
  var h = 0x811C9DC5;
  var count = 0;
  for (final l in leads) {
    for (final t in trails) {
      if (skip != null && skip(l, t)) continue;
      final s = decodeCjk([l, t], encoding);
      if (s.length != 1) continue;
      final c = s.codeUnitAt(0);
      if (c == 0xFFFD || c < 0x80) continue;
      h = _fnv(_fnv(h, l << 8 | t), c);
      count++;
    }
  }
  return (count, h);
}

Iterable<int> _range(int from, int to) sync* {
  for (var i = from; i <= to; i++) {
    yield i;
  }
}

void main() {
  group('tables match CPython codecs', () {
    test('Shift_JIS / CP932', () {
      final (count, hash) = _gridHash(CjkEncoding.shiftJis, [
        ..._range(0x81, 0x9F),
        ..._range(0xE0, 0xFC),
      ], _range(0x40, 0xFC));
      expect(count, 9604);
      expect(hash, 0xA31A7811);
    });

    test('GBK / GB18030 two-byte (GB18030-2005 A8BC)', () {
      final (count, hash) = _gridHash(
        CjkEncoding.gb18030,
        _range(0x81, 0xFE),
        _range(0x40, 0xFE),
      );
      expect(count, 23940);
      expect(hash, 0xA9AD8366);
    });

    test('Big5 / CP950', () {
      final (count, hash) = _gridHash(
        CjkEncoding.big5,
        _range(0x81, 0xFE),
        _range(0x40, 0xFE),
      );
      expect(count, 13752);
      expect(hash, 0x9DDD9717);
    });

    test('EUC-KR / CP949 (UHC)', () {
      final (count, hash) = _gridHash(
        CjkEncoding.eucKr,
        _range(0x81, 0xFE),
        _range(0x41, 0xFE),
      );
      expect(count, 17048);
      expect(hash, 0xC48CBF14);
    });

    test('GB18030 four-byte BMP ranges', () {
      var h = 0x811C9DC5;
      var count = 0;
      for (var p = 0; p < 39420; p++) {
        final b1 = p ~/ 12600 + 0x81;
        var r = p % 12600;
        final b2 = r ~/ 1260 + 0x30;
        r %= 1260;
        final bytes = [b1, b2, r ~/ 10 + 0x81, r % 10 + 0x30];
        final s = decodeCjk(bytes, CjkEncoding.gb18030);
        expect(s.length, 1, reason: 'pointer $p');
        h = _fnv(_fnv(h, p), s.codeUnitAt(0));
        count++;
      }
      expect(count, 39420);
      expect(h, 0x796599C2);
    });

    test('GB18030 four-byte supplementary planes', () {
      // U+10000 is pointer 189000: 90 30 81 30.
      expect(
        decodeCjk([0x90, 0x30, 0x81, 0x30], CjkEncoding.gb18030),
        '\u{10000}',
      );
      expect(decodeCjk([0x94, 0x39, 0xFC, 0x36], CjkEncoding.gb18030), '😀');
      // U+10FFFF is the last: E3 32 9A 35.
      expect(
        decodeCjk([0xE3, 0x32, 0x9A, 0x35], CjkEncoding.gb18030),
        '\u{10FFFF}',
      );
      // Just past it: invalid, not a crash.
      expect(
        decodeCjk([0xE3, 0x32, 0x9A, 0x36], CjkEncoding.gb18030),
        '\uFFFD',
      );
      // GB18030-2005 swaps: A8BC is \u1E3F, pointer 7457 is U+E7C7.
      expect(decodeCjk([0xA8, 0xBC], CjkEncoding.gb18030), '\u1E3F');
      expect(
        decodeCjk([0x81, 0x35, 0xF4, 0x37], CjkEncoding.gb18030),
        '\uE7C7',
      );
    });

    test('JIS X 0212 (EUC-JP three-byte)', () {
      var h = 0x811C9DC5;
      var count = 0;
      for (var l = 0xA1; l <= 0xFE; l++) {
        for (var t = 0xA1; t <= 0xFE; t++) {
          final s = decodeCjk([0x8F, l, t], CjkEncoding.eucJp);
          if (s == '\uFFFD') continue;
          expect(s.length, 1);
          h = _fnv(_fnv(h, l << 8 | t), s.codeUnitAt(0));
          count++;
        }
      }
      expect(count, 6067);
      expect(h, 0xAF812B36);
    });

    test('EUC-JP JIS X 0208 shares the Shift_JIS table (WHATWG)', () {
      // Every JIS row/cell decodes the same through both byte layouts.
      for (var row = 1; row <= 94; row++) {
        for (var cell = 1; cell <= 94; cell++) {
          final s1 = ((row + 1) >> 1) + (row <= 62 ? 0x80 : 0xC0);
          final s2 = row.isOdd
              ? cell + 0x3F + (cell >= 64 ? 1 : 0)
              : cell + 0x9E;
          final sjis = decodeCjk([s1, s2], CjkEncoding.shiftJis);
          final euc = decodeCjk([row + 0xA0, cell + 0xA0], CjkEncoding.eucJp);
          // Unmapped (or user-defined, rows 85-94) cells.
          if (sjis.contains('\uFFFD')) continue;
          expect(euc, sjis, reason: 'row $row cell $cell');
        }
      }
      expect(decodeCjk([0xA4, 0xA2], CjkEncoding.eucJp), 'あ');
      expect(decodeCjk([0xAD, 0xA1], CjkEncoding.eucJp), '①');
      expect(decodeCjk([0x8E, 0xB1], CjkEncoding.eucJp), 'ｱ');
    });

    test('single-byte areas', () {
      expect(
        decodeCjk([0x41, 0xB1, 0xDF, 0x80], CjkEncoding.shiftJis),
        'Aｱﾟ\u0080',
      );
      expect(decodeCjk([0x80], CjkEncoding.gb18030), '€');
      // User-defined Shift_JIS area → Private Use, as Windows does.
      expect(decodeCjk([0xF0, 0x40], CjkEncoding.shiftJis), '\uE000');
    });
  });

  group('declared charsets', () {
    for (final key in _hex.keys) {
      test('round trip $key', () {
        final bytes = _bytes(key);
        final text = _textOf(key);
        expect(decodeCjk(bytes, _encodingOf(key)), text);
        expect(decodeWithCharset(bytes, _encodingOf(key).key), text);
      });
    }

    test('label spellings', () {
      const labels = {
        'Shift_JIS': CjkEncoding.shiftJis,
        'shift-jis': CjkEncoding.shiftJis,
        'SJIS': CjkEncoding.shiftJis,
        'x-sjis': CjkEncoding.shiftJis,
        'Windows-31J': CjkEncoding.shiftJis,
        'cp932': CjkEncoding.shiftJis,
        'MS932': CjkEncoding.shiftJis,
        'EUC-JP': CjkEncoding.eucJp,
        'x-euc-jp': CjkEncoding.eucJp,
        'GB2312': CjkEncoding.gb18030,
        'gbk': CjkEncoding.gb18030,
        'GB18030': CjkEncoding.gb18030,
        'cp936': CjkEncoding.gb18030,
        'windows-936': CjkEncoding.gb18030,
        'Big5': CjkEncoding.big5,
        'big5-hkscs': CjkEncoding.big5,
        'cp950': CjkEncoding.big5,
        'EUC-KR': CjkEncoding.eucKr,
        'ks_c_5601-1987': CjkEncoding.eucKr,
        'KS_C_5601-1989': CjkEncoding.eucKr,
        'cp949': CjkEncoding.eucKr,
        'windows-949': CjkEncoding.eucKr,
      };
      labels.forEach((label, encoding) {
        expect(cjkEncodingForLabel(label), encoding, reason: label);
      });
      expect(cjkEncodingForLabel('windows-1252'), isNull);
      expect(cjkEncodingForLabel('utf-8'), isNull);
      // The single-byte normaliser still reports CJK labels as unknown.
      expect(normalizeCharsetName('Shift_JIS'), isNull);
    });

    test('Windows code-page numbers', () {
      expect(charsetForCodePageNumber(932), 'shiftjis');
      expect(charsetForCodePageNumber(936), 'gb18030');
      expect(charsetForCodePageNumber(949), 'euckr');
      expect(charsetForCodePageNumber(950), 'big5');
      expect(charsetForCodePageNumber(54936), 'gb18030');
      expect(charsetForCodePageNumber(51932), 'eucjp');
      expect(charsetForCodePageNumber(1252), 'cp1252');
      final bytes = _bytes('jaShort_cp932');
      expect(
        decodeWithCharset(bytes, charsetForCodePageNumber(932)!),
        _texts['jaShort'],
      );
    });

    test('XML prolog declaring a CJK encoding (FB2, DOCX…)', () {
      final body = _bytes('jaLong_euc_jp');
      final bytes = Uint8List.fromList([
        ...ascii.encode('<?xml version="1.0" encoding="EUC-JP"?><p>'),
        ...body,
        ...ascii.encode('</p>'),
      ]);
      expect(decodeXmlBytes(bytes), contains(_texts['jaLong']));
    });
  });

  group('detection without a declaration', () {
    const expected = {
      'jaLong_cp932': CjkEncoding.shiftJis,
      'jaLong_euc_jp': CjkEncoding.eucJp,
      'zhHansLong_gb18030': CjkEncoding.gb18030,
      'zhHantLong_cp950': CjkEncoding.big5,
      'koLong_cp949': CjkEncoding.eucKr,
      'jaShort_cp932': CjkEncoding.shiftJis,
      'jaShort_euc_jp': CjkEncoding.eucJp,
      'zhHansShort_gb18030': CjkEncoding.gb18030,
      'zhHantShort_cp950': CjkEncoding.big5,
      'koShort_cp949': CjkEncoding.eucKr,
      'jaMixed_cp932': CjkEncoding.shiftJis,
      'jaMixed_euc_jp': CjkEncoding.eucJp,
      'zhMixed_gb18030': CjkEncoding.gb18030,
      'koMixed_cp949': CjkEncoding.eucKr,
      'halfKana_cp932': CjkEncoding.shiftJis,
      'halfKana_euc_jp': CjkEncoding.eucJp,
      'uhcExt_cp949': CjkEncoding.eucKr,
      'jis0212_euc_jp': CjkEncoding.eucJp,
      'jaKatakana_cp932': CjkEncoding.shiftJis,
      'zhNews_gb18030': CjkEncoding.gb18030,
      'zhHantNews_cp950': CjkEncoding.big5,
      'koNews_cp949': CjkEncoding.eucKr,
    };
    expected.forEach((key, encoding) {
      test(key, () {
        final bytes = _bytes(key);
        expect(detectCjkEncoding(bytes), encoding);
        expect(decodeTextBytes(bytes), _textOf(key));
      });
    });

    test('repeated paragraphs (a whole book) and CRLF line ends', () {
      for (final key in [
        'jaLong_cp932',
        'jaLong_euc_jp',
        'zhHansLong_gb18030',
        'zhHantLong_cp950',
        'koLong_cp949',
      ]) {
        final para = _bytes(key);
        final bytes = Uint8List.fromList([
          for (var i = 0; i < 400; i++) ...[...para, 0x0D, 0x0A, 0x0D, 0x0A],
        ]);
        expect(bytes.length, greaterThan(1 << 16)); // past the sample size
        expect(detectCjkEncoding(bytes), _encodingOf(key), reason: key);
        final text = decodeTextBytes(bytes);
        expect(text.startsWith(_textOf(key)), isTrue, reason: key);
        expect(text.contains('\uFFFD'), isFalse, reason: key);
      }
    });

    test('a few corrupted bytes in a long file are tolerated', () {
      final para = _bytes('zhHansLong_gb18030');
      final bytes = Uint8List.fromList([
        for (var i = 0; i < 20; i++) ...[...para, 0x0A],
      ]);
      bytes[500] = 0xFF;
      bytes[1001] = 0x20;
      expect(detectCjkEncoding(bytes), CjkEncoding.gb18030);
    });

    test('BOM and UTF-8 still win', () {
      final text = _texts['jaLong']!;
      expect(decodeTextBytes(Uint8List.fromList(utf8.encode(text))), text);
      expect(
        decodeTextBytes(
          Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]),
        ),
        text,
      );
    });
  });

  group('malformed input', () {
    test('invalid bytes become U+FFFD; ASCII after a bad lead survives', () {
      expect(decodeCjk([0x82, 0x20, 0x41], CjkEncoding.shiftJis), '\uFFFD A');
      expect(decodeCjk([0xA0, 0xFD, 0xFF], CjkEncoding.shiftJis), '\uFFFD' * 3);
      expect(decodeCjk([0xA4, 0x41], CjkEncoding.eucJp), '\uFFFDA');
      expect(decodeCjk([0x8E, 0xE0], CjkEncoding.eucJp), '\uFFFD');
      expect(decodeCjk([0x8F, 0xA1, 0x41], CjkEncoding.eucJp), '\uFFFDA');
      expect(
        decodeCjk([0xFF, 0xB0, 0x0A], CjkEncoding.gb18030),
        '\uFFFD\uFFFD\n',
      );
      expect(decodeCjk([0x81, 0x30, 0x41], CjkEncoding.gb18030), '\uFFFD0A');
      expect(decodeCjk([0xA4, 0x0A], CjkEncoding.big5), '\uFFFD\n');
      expect(decodeCjk([0x80, 0xFF], CjkEncoding.big5), '\uFFFD\uFFFD');
      expect(decodeCjk([0xB0, 0x31], CjkEncoding.eucKr), '\uFFFD1');
    });

    test('a truncated trailing lead byte', () {
      for (final key in [
        'jaShort_cp932',
        'jaShort_euc_jp',
        'zhHansShort_gb18030',
        'zhHantShort_cp950',
        'uhcExt_cp949',
      ]) {
        final full = _bytes(key);
        final cut = Uint8List.sublistView(full, 0, full.length - 1);
        final text = _textOf(key);
        final decoded = decodeCjk(cut, _encodingOf(key));
        expect(
          decoded,
          '${text.substring(0, text.length - 1)}\uFFFD',
          reason: key,
        );
        // Detection does not hold the cut-off byte against the file.
        expect(detectCjkEncoding(cut), _encodingOf(key), reason: key);
      }
      expect(
        decodeCjk([0x81, 0x30, 0x81], CjkEncoding.gb18030),
        '\uFFFD0\uFFFD',
      );
      expect(decodeCjk([0x8F, 0xB0], CjkEncoding.eucJp), '\uFFFD\uFFFD');
    });

    test('random bytes never throw', () {
      final rng = Random(1234);
      for (var round = 0; round < 300; round++) {
        final bytes = Uint8List.fromList([
          for (var i = 0; i < rng.nextInt(400); i++) rng.nextInt(256),
        ]);
        for (final e in CjkEncoding.values) {
          final s = decodeCjk(bytes, e);
          expect(s.runes.length, lessThanOrEqualTo(bytes.length));
        }
        decodeTextBytes(bytes);
      }
    });

    test('cjkBytesNeeded finds a dangling lead byte', () {
      expect(cjkBytesNeeded([0x82, 0xA0], CjkEncoding.shiftJis), 0);
      expect(cjkBytesNeeded([0x82, 0xA0, 0x83], CjkEncoding.shiftJis), 1);
      expect(cjkBytesNeeded([0xB1], CjkEncoding.shiftJis), 0); // half kana
      expect(cjkBytesNeeded([0x8F], CjkEncoding.eucJp), 2);
      expect(cjkBytesNeeded([0x8F, 0xB0], CjkEncoding.eucJp), 1);
      expect(cjkBytesNeeded([0x81, 0x30], CjkEncoding.gb18030), 2);
      expect(cjkBytesNeeded([0x81, 0x30, 0x81], CjkEncoding.gb18030), 1);
      expect(cjkBytesNeeded([0xA4], CjkEncoding.big5), 1);
      expect(cjkBytesNeeded([0xB0], CjkEncoding.eucKr), 1);
      expect(cjkBytesNeeded([], CjkEncoding.eucKr), 0);
    });
  });

  group('Latin negatives: no CJK misdetection', () {
    const samples = <(String, String)>[
      (
        'cp1252',
        'À la fin de l’été, nous sommes allés à la mer. Où êtes-vous ? '
            'Ça va très bien, merci. Le garçon a mangé une crème brûlée '
            'à côté de la fenêtre, et sa sœur a lu « Les Misérables ».',
      ),
      (
        'cp1252',
        'Über die Brücke gingen fünf Männer. Die Größe der Straße war '
            'außergewöhnlich; sie aßen Brötchen und tranken Kaffee. '
            'Übergrößenträger, Mädchen, Bär, Öl, Füße, schön.',
      ),
      (
        'cp1252',
        '¿Dónde está el niño? ¡Qué día! El señor Muñoz comió jamón en '
            'la montaña. Él dijo: “Mañana iremos a León y Córdoba”.',
      ),
      (
        'cp1252',
        'Ação, coração e informação: São Paulo não é só café. '
            'Ele está à espera da irmã na estação.',
      ),
      ('cp1252', 'Þór á ðá. Ég heiti Guðrún og bý í Reykjavík. Það er gott.'),
      ('cp1252', 'Grüße'),
      ('cp1252', 'naïveté'),
      ('cp1252', 'Ça va?'),
      ('cp1252', 'ÀÉÎÕÜ àéîõü ÆØÅ æøå'),
      (
        'cp1254',
        'Işık ağır ağır söndü. Çocuklar bahçede oynuyor, öğretmen '
            'şarkı söylüyor. İstanbul’da güzel bir gün; ılık rüzgâr esiyor.',
      ),
      ('cp1254', 'ığşİ Işık'),
      ('cp1254', 'Ağaç, çiçek, böğürtlen, ışık, üşümek, şeftali.'),
      (
        'cp1250',
        'Zażółć gęślą jaźń. Pchnąć w tę łódź jeża lub ośm skrzyń fig. '
            'Příliš žluťoučký kůň úpěl ďábelské ódy.',
      ),
      (
        'macroman',
        'À la fin de l’été, nous sommes allés à la mer. Où êtes-vous ? '
            'Ça va très bien, merci — c’est génial…',
      ),
      (
        'cp1251',
        'Все счастливые семьи похожи друг на друга, каждая несчастливая '
            'семья несчастлива по-своему. Всё смешалось в доме Облонских.',
      ),
      ('cp1251', 'Привет, мир!'),
      ('cp1251', 'В чащах юга жил бы цитрус? Да, но фальшивый экземпляр!'),
      (
        'koi8r',
        'Все счастливые семьи похожи друг на друга, каждая несчастливая '
            'семья несчастлива по-своему.',
      ),
      (
        'cp866',
        'Все счастливые семьи похожи друг на друга, каждая несчастливая '
            'семья несчастлива по-своему.',
      ),
      (
        'cp1253',
        'Ξεσκεπάζω την ψυχοφθόρα βδελυγμία. Η Ελλάδα είναι μια χώρα '
            'της νοτιοανατολικής Ευρώπης.',
      ),
    ];
    for (final (codePage, text) in samples) {
      final label = text.length > 24 ? '${text.substring(0, 24)}…' : text;
      test('$codePage: $label', () {
        final bytes = _encode(text, codePage);
        expect(detectCjkEncoding(bytes), isNull);
        // Long enough samples also round-trip through the full detector.
        if (text.length > 40) {
          expect(decodeTextBytes(bytes), text);
        }
      });
    }

    test('ISO-8859-1 bytes (no C1 punctuation)', () {
      const text = 'Le cœur a ses raisons que la raison ne connaît point.';
      final bytes = Uint8List.fromList(
        latin1.encode(text.replaceAll('œ', 'oe')),
      );
      expect(detectCjkEncoding(bytes), isNull);
      expect(decodeTextBytes(bytes), text.replaceAll('œ', 'oe'));
    });

    test('a whole book of Western, Cyrillic and Greek text', () {
      for (final (codePage, text) in samples.where((s) => s.$2.length > 80)) {
        final bytes = _encode('$text\r\n' * 300, codePage);
        expect(detectCjkEncoding(bytes), isNull, reason: codePage);
      }
    });

    test('random binary-ish noise', () {
      final rng = Random(42);
      for (var round = 0; round < 200; round++) {
        final n = 50 + rng.nextInt(5000);
        final highOnly = round.isEven;
        final bytes = Uint8List.fromList([
          for (var i = 0; i < n; i++)
            highOnly ? 0x80 + rng.nextInt(128) : rng.nextInt(256),
        ]);
        expect(detectCjkEncoding(bytes), isNull, reason: 'round $round');
      }
    });

    test('high-byte text mixed with ASCII words', () {
      // Cyrillic words of even length only: every pair is a valid GBK
      // code, but the "characters" are not plausible Chinese.
      final words = ['мама', 'папа', 'дома', 'окно', 'река', 'лето', 'небо'];
      final rng = Random(7);
      final text = [
        for (var i = 0; i < 300; i++) words[rng.nextInt(words.length)],
      ].join(' ');
      for (final cp in ['cp1251', 'koi8r', 'cp866']) {
        expect(detectCjkEncoding(_encode(text, cp)), isNull, reason: cp);
      }
    });
  });

  group('extractors end to end', () {
    Future<String> txtText(Uint8List bytes) async {
      final ing = await ingest(const TxtExtractor(), bytes, format: 'txt');
      return ing.texts.join('\n');
    }

    test('TXT: Shift_JIS, EUC-JP, GBK, Big5, EUC-KR', () async {
      for (final key in [
        'jaLong_cp932',
        'jaLong_euc_jp',
        'zhHansLong_gb18030',
        'zhHantLong_cp950',
        'koLong_cp949',
      ]) {
        final text = await txtText(_bytes(key));
        final expected = _textOf(key);
        expect(text, contains(expected.substring(0, 12)), reason: key);
        expect(text.contains('\uFFFD'), isFalse, reason: key);
      }
    });

    Future<String> htmlText(List<int> bytes) async {
      final result = await const HtmlExtractor().extract(
        Uint8List.fromList(bytes),
        fileName: 'page.html',
      );
      return result.blocks.map((b) => b.text).join('\n');
    }

    List<int> page(String head, Uint8List body) => [
      ...ascii.encode('<html><head>$head<title>t</title></head><body><p>'),
      ...body,
      ...ascii.encode('</p></body></html>'),
    ];

    test('HTML: <meta charset> names the CJK encoding', () async {
      final cases = {
        '<meta charset="Shift_JIS">': 'jaLong_cp932',
        '<meta charset=euc-jp>': 'jaLong_euc_jp',
        '<meta http-equiv="Content-Type" content="text/html; '
                'charset=gb2312">':
            'zhHansLong_gb18030',
        "<meta charset='big5'>": 'zhHantLong_cp950',
        '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; '
                'charset=ks_c_5601-1987">':
            'koLong_cp949',
        // Short bodies that detection alone would not be sure about.
        '<meta charset="windows-31j">': 'jaShort_cp932',
        '<meta charset="GBK">': 'gb4byte_gb18030',
        '<meta charset="x-sjis">': 'necSpecial_cp932',
      };
      for (final MapEntry(key: head, value: key) in cases.entries) {
        final text = await htmlText(page(head, _bytes(key)));
        expect(text, contains(_textOf(key)), reason: head);
      }
    });

    test('HTML: undeclared CJK is detected', () async {
      for (final key in [
        'jaLong_cp932',
        'zhHansLong_gb18030',
        'zhHantLong_cp950',
        'koLong_cp949',
      ]) {
        final text = await htmlText(page('', _bytes(key)));
        expect(text, contains(_textOf(key)), reason: key);
      }
    });

    test('HTML: a stale legacy meta on a UTF-8 page is ignored', () async {
      final body = Uint8List.fromList(utf8.encode(_texts['zhHansLong']!));
      final text = await htmlText(page('<meta charset="gb2312">', body));
      expect(text, contains(_texts['zhHansLong']));
    });

    test('HTML: Latin-1 labelled Western text is unaffected', () async {
      const fr = 'À la fin de l’été, nous sommes allés à la mer.';
      final text = await htmlText(
        page('<meta charset="iso-8859-1">', _encode(fr, 'cp1252')),
      );
      expect(text, contains(fr));
    });

    Future<List<String>> rtfTexts(String source) async {
      final ing = await ingest(
        const RtfExtractor(),
        Uint8List.fromList(latin1.encode(source)),
        format: 'rtf',
      );
      return ing.texts;
    }

    test(r"RTF: \ansicpg932 with \'hh pairs and literal trail bytes", () async {
      final texts = await rtfTexts(
        r'{\rtf1\ansi\ansicpg932\deff0'
        r'{\fonttbl{\f0\fnil\fcharset128 MS Mincho;}}'
        r'\f0 '
        r"\'83A\'83C\'83\\\'83|\'83\{\'82\'b1\'82\'f1\'82\'c9\'82\'bf"
        r"\'82\'cd\'81B\par}",
      );
      expect(texts, ['アイソポボこんにちは。']);
    });

    test(r'RTF: \fcharset fonts in a Western document', () async {
      final texts = await rtfTexts(
        r'{\rtf1\ansi\ansicpg1252\deff0'
        r'{\fonttbl{\f0\froman\fcharset0 Times;}'
        r'{\f1\fnil\fcharset134 SimSun;}{\f2\fnil\fcharset136 MingLiU;}'
        r'{\f3\fnil\fcharset129 Batang;}{\f4\fnil\fcharset128 MS Gothic;}}'
        r"\f0 Caf\'e9: {\f1 \'bc\'f2\'cc\'e5\'d6\'d0\'ce\'c4\'a1\'a3}\par "
        r"{\f2 \'a4\'a4\'a4\'e5\'ae\'d1\'c4y\'a1C}\par "
        r"{\f3 \'c7\'d1\'b1\'b9\'be\'ee \'c3\'a5. \'8cc\'b9\'e6}\par "
        r"{\f4 \'82\'a0\'83A}\par}",
      );
      expect(texts, ['Café: 简体中文。', '中文書籍。', '한국어 책. 똠방', 'あア']);
    });

    test(
      r'RTF: \ansicpg949 document code page and \u with fallbacks',
      () async {
        final texts = await rtfTexts(
          r'{\rtf1\ansi\ansicpg949\deff0{\fonttbl{\f0\fnil Gulim;}}'
          r"\f0 \'c7\'d1\'b1\'b9\'be\'ee \uc2\u54620\'c7\'d1.\par}",
        );
        expect(texts, ['한국어 한.']);
      },
    );
  });
}
