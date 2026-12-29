import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kira/models/novel.dart';
import 'package:kira/models/novel_reader_rich.dart';
import 'package:kira/models/novel_reader_settings.dart';
import 'package:kira/pages/novel_reader/novel_reader_document.dart';
import 'package:kira/pages/novel_reader/novel_reader_page_view.dart';
import 'package:kira/pages/novel_reader/novel_reader_rich_text.dart';
import 'package:kira/pages/novel_reader/novel_reader_viewport.dart';
import 'package:kira/pages/novel_reader/novel_vertical_text.dart';
import 'package:kira/pages/novel_reader/novel_visible_text_range.dart';
import 'package:kira/theme/novel_reader_theme.dart';
import 'package:kira/utils/novel_tts/novel_tts_controller.dart';

import '../../test_helpers.dart';

const _style = TextStyle(fontSize: 20, height: 1.5, letterSpacing: 0);

NovelVerticalLayout _layout(
  String text, {
  double extent = 100,
  int start = 0,
  int? end,
}) => NovelVerticalLayout(
  TextSpan(text: text, style: _style),
  textScaler: TextScaler.noScaling,
  extent: extent,
  start: start,
  end: end,
);

/// 按列切出的原文，便于直接核对断列位置。
List<String> _columns(String text, {double extent = 100}) {
  final offsets = _layout(text, extent: extent).columnOffsets;
  return [
    for (var i = 0; i + 1 < offsets.length; i++)
      text.substring(offsets[i], offsets[i + 1]),
  ];
}

NovelReaderDocument _document([int count = 60]) => NovelReaderDocument([
  NovelReaderEntry(
    entryIndex: 0,
    entry: const NovelContentEntry(name: '第一章', contentType: 1),
    paragraphs: [
      for (var i = 0; i < count; i++)
        '　　「第$i段開頭。」${'雨聲漸漸變大，沒有人記得是誰寫的。' * (i % 5 + 1)}Hello World 結束',
    ],
  ),
]);

void main() {
  setUp(setupSecureCredentialStoreForTest);
  tearDown(teardownSecureCredentialStoreForTest);

  test('按列高分列，列距等于横排行高', () {
    expect(_columns('一二三四五六七'), ['一二三四五', '六七']);
    final layout = _layout('一二三四五六七');
    expect(layout.pitch, 30);
    expect(layout.width, 60);
    expect(_layout('').columnCount, 1);
    expect(_columns('一二\n三四'), ['一二\n', '三四']);
  });

  test('避头避尾：标点不落列首，前引号不落列尾', () {
    expect(_columns('一二三四五，六'), ['一二三四', '五，六']);
    expect(_columns('一二三四「五六」'), ['一二三四', '「五六」']);
    expect(_columns('一二三四五。」六'), ['一二三四', '五。」六']);
    // 连续标点放不下时仍须断开，不能死循环或丢字。
    final long = '。' * 23;
    expect(_columns(long).join(), long);
  });

  test('西文与组合字符不被拆散，超长单词按列高切开', () {
    // 测试字体每个字母 20 宽：Hello 恰好占满一列。
    expect(_columns('一Hello二'), ['一', 'Hello', '二']);
    expect(_columns('一二三四12五'), ['一二三四12', '五']);
    const url = 'https://example.com/a/long/path';
    expect(_columns(url).join(), url);
    expect(_columns(url).length, greaterThan(1));
    expect(_columns('一二三四👨‍👩‍👧五'), ['一二三四👨‍👩‍👧', '五']);
  });

  test('任一列起始的片段与整段分列一致', () {
    final text = _document(5).source.first.paragraphs.join('Tokyo 2024 年');
    final offsets = _layout(text, extent: 170).columnOffsets;
    for (var first = 0; first + 1 < offsets.length; first++) {
      final part = _layout(
        text,
        extent: 170,
        start: offsets[first],
      ).columnOffsets;
      expect(part.skip(1), offsets.skip(first + 1));
    }
  });

  testWidgets('链接点击命中对应的字，可见区间按列计算', (tester) async {
    var taps = 0;
    final tap = TapGestureRecognizer()..onTap = () => taps++;
    addTearDown(tap.dispose);
    await tester.pumpWidget(
      wrapWithApp(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            height: 100,
            child: NovelVerticalText(
              textScaler: TextScaler.noScaling,
              span: TextSpan(
                style: _style,
                children: [
                  const TextSpan(text: '一二三四五六'),
                  TextSpan(text: '七', recognizer: tap),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final box = tester.renderObject<RenderNovelVerticalText>(
      find.byType(NovelVerticalText),
    );
    expect(box.size, const Size(60, 100));
    // 第二列（左）第二字是「七」。
    await tester.tapAt(const Offset(15, 30));
    expect(taps, 1);
    await tester.tapAt(const Offset(45, 30));
    expect(taps, 1);
    expect(box.visibleRange(0, 60), (0, 7));
    expect(box.visibleRange(30, 60), (0, 5));
    expect(box.visibleRange(60, 90), isNull);
  });

  group('阅读视图', () {
    const target = NovelReaderAnchor(entryIndex: 0);
    final document = _document();

    Future<void> settle(WidgetTester tester) async {
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('直排翻页默认右到左，逐页覆盖全文且不溢出', (tester) async {
      final key = GlobalKey<NovelReaderPageViewState>();
      final seen = <int, int>{};
      var end = 0;
      Future<void> mount(NovelReaderSettings settings) => tester.pumpWidget(
        wrapWithApp(
          NovelReaderPageView(
            key: key,
            document: document,
            settings: settings,
            palette: NovelReaderPalette.resolve(settings, Brightness.light),
            target: target,
            jumpRevision: 0,
            emptyChapterText: 'empty',
            contentPadding: const EdgeInsets.fromLTRB(0, 40, 0, 20),
            onPosition: (_) {},
            onVisibleText: (ranges) {
              for (final range in ranges) {
                // 同一页可能重复上报；新页必须紧接已读位置，不漏字。
                final read = seen[range.itemIndex] ?? 0;
                if (range.end <= read) continue;
                expect(range.start, read);
                seen[range.itemIndex] = range.end;
              }
            },
            toolbarVisible: false,
            onTap: () {},
            onBoundary: (_) => end++,
          ),
        ),
      );
      const settings = NovelReaderSettings(
        mode: NovelReaderMode.paged,
        verticalText: true,
        instantPageTurn: true,
      );
      await mount(settings);
      await settle(tester);
      for (var page = 0; page < 400 && end == 0; page++) {
        await tester.tapAt(const Offset(20, 300));
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(end, 1);
      for (var item = 0; item < document.itemCount; item++) {
        expect(seen[item], document.paragraphAt(item).text.length);
      }
      expect(key.currentState!.currentLocation!.progress, 1);
    });

    testWidgets('翻页模式切换横排与直排停在同一段', (tester) async {
      final key = GlobalKey<NovelReaderPageViewState>();
      var ranges = <NovelVisibleTextRange>[];
      Future<void> mount(bool vertical) async {
        final settings = NovelReaderSettings(
          mode: NovelReaderMode.paged,
          verticalText: vertical,
          instantPageTurn: true,
        );
        await tester.pumpWidget(
          wrapWithApp(
            NovelReaderPageView(
              key: key,
              document: document,
              settings: settings,
              palette: NovelReaderPalette.resolve(settings, Brightness.light),
              target: target,
              jumpRevision: 0,
              emptyChapterText: 'empty',
              contentPadding: EdgeInsets.zero,
              onVisibleText: (value) => ranges = value,
              onPosition: (_) {},
              toolbarVisible: false,
              onTap: () {},
            ),
          ),
        );
        await settle(tester);
      }

      await mount(false);
      for (var page = 0; page < 6; page++) {
        key.currentState!.nextPage();
        await tester.pump();
      }
      await settle(tester);
      for (final vertical in [true, false]) {
        final before = ranges.first;
        expect(before.itemIndex, greaterThan(5));
        await mount(vertical);
        // 切换后的页面仍包含原来那一页的第一个字。
        expect(
          ranges.any(
            (range) =>
                range.itemIndex == before.itemIndex &&
                range.start <= before.start &&
                range.end > before.start,
          ),
          isTrue,
        );
      }
    });

    testWidgets('直排滚动由右向左，恢复位置并统计可见文字', (tester) async {
      final key = GlobalKey<NovelReaderViewportState>();
      NovelReaderLocation? location;
      var ranges = <NovelVisibleTextRange>[];
      var revision = 0;
      Future<void> mount(NovelReaderAnchor anchor, {bool vertical = true}) {
        final settings = NovelReaderSettings(verticalText: vertical);
        return tester.pumpWidget(
          wrapWithApp(
            NovelReaderViewport(
              key: key,
              document: document,
              settings: settings,
              palette: NovelReaderPalette.resolve(settings, Brightness.light),
              target: anchor,
              jumpRevision: revision,
              onPosition: (value) => location = value,
              onVisibleText: (value) => ranges = value,
              onTap: () {},
            ),
          ),
        );
      }

      await mount(target);
      await settle(tester);
      expect(location!.itemIndex, 0);
      expect(ranges.first.start, 0);
      // 首段在右侧，向右拖才前进。
      final first = tester.getRect(find.byType(NovelVerticalText).first);
      expect(first.right, greaterThan(700));
      await tester.drag(find.byType(NovelReaderViewport), const Offset(700, 0));
      await settle(tester);
      expect(location!.itemIndex, greaterThan(0));

      // 段内位置（负比例）与跳转均可还原。
      final saved = location!;
      revision++;
      await mount(const NovelReaderAnchor(entryIndex: 0, paragraphIndex: 40));
      await settle(tester);
      expect(location!.itemIndex, 40);
      revision++;
      await mount(saved.anchor);
      await settle(tester);
      expect(location!.itemIndex, saved.itemIndex);
      expect(
        location!.anchor.alignment,
        moreOrLessEquals(saved.anchor.alignment, epsilon: 0.01),
      );

      // 滚轮向下等于继续往后读。
      final pointer = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(const Offset(400, 300));
      final before = location!.progress;
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 300)));
      await settle(tester);
      expect(location!.progress, greaterThan(before));

      final item = location!.itemIndex;
      await mount(saved.anchor, vertical: false);
      await settle(tester);
      expect(location!.itemIndex, item);
      expect(find.byType(NovelVerticalText), findsNothing);
    });

    for (final paged in [true, false]) {
      testWidgets('直排插图、书内链接、章间花饰与朗读标记不溢出 paged=$paged', (tester) async {
        final rich = NovelReaderDocument([
          for (var entry = 0; entry < 3; entry++)
            NovelReaderEntry(
              entryIndex: entry,
              entry: NovelContentEntry(name: '章$entry', contentType: 1),
              paragraphs: const ['點擊註釋', '', '結尾'],
              richParagraphs: const {
                0: NovelReaderRichParagraph(
                  heading: true,
                  runs: [
                    NovelReaderTextRun(
                      start: 2,
                      end: 4,
                      target: NovelReaderTarget(
                        entryIndex: 2,
                        paragraphIndex: 2,
                      ),
                    ),
                  ],
                ),
                1: NovelReaderRichParagraph(
                  imagePath: 'missing.png',
                  imageAspectRatio: 0.5,
                ),
              },
            ),
        ]);
        final links = <NovelReaderTarget>[];
        final ready = ValueNotifier<Set<NovelTtsParagraphKey>>({
          rich.paragraphAt(2).ttsKey,
        });
        addTearDown(ready.dispose);
        final settings = NovelReaderSettings(
          mode: paged ? NovelReaderMode.paged : NovelReaderMode.scroll,
          verticalText: true,
        );
        final palette = NovelReaderPalette.resolve(settings, Brightness.light);
        bool chapterStart(NovelReaderParagraph paragraph) =>
            paragraph.paragraphIndex == 0;
        await tester.pumpWidget(
          wrapWithApp(
            paged
                ? NovelReaderPageView(
                    document: rich,
                    settings: settings,
                    palette: palette,
                    target: target,
                    jumpRevision: 0,
                    emptyChapterText: 'empty',
                    contentPadding: EdgeInsets.zero,
                    chapterStart: chapterStart,
                    onPosition: (_) {},
                    onLink: links.add,
                    ttsHighlight: target,
                    ttsReady: ready,
                    toolbarVisible: false,
                    onTap: () {},
                  )
                : NovelReaderViewport(
                    document: rich,
                    settings: settings,
                    palette: palette,
                    target: target,
                    jumpRevision: 0,
                    chapterStart: chapterStart,
                    onPosition: (_) {},
                    onLink: links.add,
                    ttsHighlight: target,
                    ttsReady: ready,
                    seam: const Text('加载失败'),
                    headSeam: const Text('加载失败'),
                    onTap: () {},
                  ),
          ),
        );
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.takeException(), isNull);
        final image = tester.getSize(find.byType(NovelInlineImage).first);
        expect(image.width / image.height, moreOrLessEquals(0.5));
        final body = find.descendant(
          of: find.byType(NovelRichText).first,
          matching: find.byType(NovelVerticalText),
        );
        final rect = tester.getRect(body);
        // 第三个字是链接。
        await tester.tapAt(rect.topCenter + const Offset(0, 50));
        await tester.pump(const Duration(milliseconds: 400));
        expect(links.single.entryIndex, 2);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
