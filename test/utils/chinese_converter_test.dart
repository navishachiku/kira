import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kira/models/novel.dart';
import 'package:kira/models/novel_reader_rich.dart';
import 'package:kira/utils/chinese_converter.dart';
import 'package:kira/utils/novel_traditional.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final converter = ChineseConverter.parse(
    File('assets/opencc/s2tw.txt').readAsStringSync(),
  );
  setUp(() => ChineseConverter.instance = converter);
  tearDown(() {
    NovelTraditional.instance.enabled = false;
    ChineseConverter.instance = null;
  });

  test('按词转换一简对多繁，且长度不变', () {
    const cases = {
      '她的头发散落，后来皇后里的发型师把头发剪了': '她的頭髮散落，後來皇后裡的髮型師把頭髮剪了',
      '三公里外的台风只剩一只猫': '三公里外的颱風只剩一隻貓',
      '这只是个复杂的面条故事': '這只是個複雜的麵條故事',
      '钟表匠钟情于钟声，松了一口气': '鐘錶匠鍾情於鐘聲，鬆了一口氣',
      '“你干什么！”': '“你幹什麼！”',
      '舞台与平台': '舞台與平台',
      'ABC 123 😀𠮷': 'ABC 123 😀𠮷',
      '': '',
    };
    cases.forEach((source, expected) {
      expect(converter.convert(source), expected);
      expect(expected.length, source.length);
    });
  });

  test('词库中每一项都保持 UTF-16 长度', () {
    for (final line in File('assets/opencc/s2tw.txt').readAsLinesSync()) {
      final parts = line.split('\t');
      if (line.startsWith('#') || parts.length < 2) continue;
      expect(parts.last.length, parts[parts.length - 2].length, reason: line);
    }
  });

  test('已是繁体的文本保持原样', () {
    const text = '三公里外的皇后說，這只是一個故事，里香乾杯。';
    expect(converter.convert(text), text);
    expect(converter.convert('里香'), '里香');
  });

  test('正文转换保留下标、段落数、样式区间与图片，繁体章节不动', () async {
    const rich = NovelReaderRichParagraph(
      runs: [NovelReaderTextRun(start: 1, end: 3, bold: true)],
      imagePath: 'a.png',
      imageAlt: '头发',
    );
    const traditional = ['皇后說這只是一個故事'];
    final result = await NovelTraditional.convertEntries(const [
      NovelReaderEntry(
        entryIndex: 0,
        entry: NovelContentEntry(name: '第一章 开始', contentType: 1),
        paragraphs: ['　　头发', '', '后来'],
        richParagraphs: {0: rich},
        showTitle: false,
      ),
      NovelReaderEntry(
        entryIndex: 1,
        entry: NovelContentEntry(name: '', contentType: 2, content: 'url'),
      ),
      NovelReaderEntry(
        entryIndex: 2,
        entry: NovelContentEntry(name: '終章', contentType: 1),
        paragraphs: traditional,
      ),
    ]);
    expect(result.map((entry) => entry.entryIndex), [0, 1, 2]);
    expect(result[0].name, '第一章 開始');
    expect(result[0].paragraphs, ['　　頭髮', '', '後來']);
    expect(result[0].showTitle, isFalse);
    expect(result[0].richParagraphs[0]!.runs, same(rich.runs));
    expect(result[0].richParagraphs[0]!.imagePath, 'a.png');
    expect(result[0].richParagraphs[0]!.imageAlt, '頭髮');
    expect(result[1].imageUrl, 'url');
    expect(result[2].paragraphs, same(traditional));
  });

  test('原书排版只转换文字，不改标签、样式与脚本', () async {
    expect(
      await NovelTraditional.convertHtml(
        '<style>.头{font:"简体"}</style><p title="头">头发<b>后来</b></p>'
        '<script>var 头="发"</script>',
      ),
      '<style>.头{font:"简体"}</style><p title="头">頭髮<b>後來</b></p>'
      '<script>var 头="发"</script>',
    );
  });

  test('应用内置词库可从资源加载', () async {
    ChineseConverter.instance = null;
    expect((await ChineseConverter.load()).convert('头发'), '頭髮');
  });
}
