import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kira/pages/comic_detail/reading_actions.dart';
import 'package:kira/utils/duo_display.dart';
import 'package:kira/widgets/duo_display_scope.dart';
import 'package:kira/widgets/fold_aware_grid.dart';

import '../test_helpers.dart';

const _closed = DuoDisplay(
  viewSize: Size(466, 678),
  barEdge: DuoBarEdge.right,
  occlusions: [
    Rect.fromLTWH(382, 0, 84, 170),
    Rect.fromLTWH(399.7, 29.3, 37, 37),
  ],
);
const _innerPortrait = DuoDisplay(
  viewSize: Size(669, 951),
  foldBounds: Rect.fromLTWH(0, 455.5, 669, 40),
  occlusions: [Rect.fromLTWH(535, 0, 134, 82)],
);
const _book = DuoDisplay(
  viewSize: Size(951, 669),
  barEdge: DuoBarEdge.right,
  foldBounds: Rect.fromLTWH(455.5, 0, 40, 669),
  halfOpened: true,
  occlusions: [Rect.fromLTWH(867, 0, 84, 120)],
);

/// 通话、播放等实时活动会撑高侧栏顶部的系统占用区。
DuoDisplay _innerWithStatus(double height) => DuoDisplay(
  viewSize: const Size(951, 669),
  barEdge: DuoBarEdge.right,
  foldBounds: const Rect.fromLTWH(455.5, 0, 40, 669),
  occlusions: [Rect.fromLTWH(867, 0, 84, height)],
);

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => _count++),
    child: Text('count:$_count'),
  );
}

void main() {
  late ValueNotifier<DuoDisplay> display;

  setUp(() => display = ValueNotifier(DuoDisplay.none));
  tearDown(() => display.dispose());

  void pose(WidgetTester tester, DuoDisplay value) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = value.viewSize
      ..padding = FakeViewPadding(
        right: value.barEdge == DuoBarEdge.right ? 84 : 0,
        top: value.barEdge == null ? 82 : 0,
        bottom: 34,
      )
      ..viewPadding = tester.view.padding;
    display.value = value;
  }

  Widget app(Widget home) => wrapWithApp(
    home,
    wrapInScaffold: false,
    builder: (_, child) => DuoDisplayRoot(display: display, child: child!),
  );

  testWidgets('外屏页面内容避开侧栏，返回按钮在状态栏下方且不重复', (tester) async {
    addTearDown(tester.view.reset);
    pose(tester, _closed);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => DuoPageFrame(
                  child: Builder(
                    builder: (context) => Scaffold(
                      appBar: AppBar(
                        automaticallyImplyLeading: DuoPageFrame.implyLeading(
                          context,
                        ),
                        title: const Text('detail'),
                      ),
                      body: const SizedBox.expand(key: Key('body')),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.getRect(find.byKey(const Key('body'))).right, 382);
    final back = tester.getRect(find.byType(BackButton));
    expect(back.top, greaterThanOrEqualTo(170));
    expect(back.left, greaterThanOrEqualTo(382));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsNothing);
  });

  testWidgets('浮动按钮进侧栏且可点击；无侧栏时留在内容区；页面切走后消失', (tester) async {
    addTearDown(tester.view.reset);
    var taps = 0;
    final offstage = ValueNotifier(false);
    addTearDown(offstage.dispose);
    pose(tester, _closed);
    await tester.pumpWidget(
      app(
        DuoSideFrame(
          reserveFloating: true,
          // 模拟主界面分支：Overlay 只覆盖内容区。
          child: ValueListenableBuilder(
            valueListenable: offstage,
            builder: (_, hidden, child) =>
                Offstage(offstage: hidden, child: child),
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => DuoPageFrame(
                  child: Scaffold(
                    floatingActionButton: DuoSideFloating(
                      child: DuoFloatingLabel(
                        heroTag: 'read',
                        icon: const Icon(Icons.play_arrow),
                        label: '第15卷 · 46.85%',
                        onPressed: () => taps++,
                        extended: FloatingActionButton.extended(
                          heroTag: 'read',
                          onPressed: () => taps++,
                          label: const Text('wide'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fab = find.byType(FloatingActionButton);
    final rect = tester.getRect(fab);
    expect(rect.left, greaterThanOrEqualTo(382));
    expect(rect.right, lessThanOrEqualTo(466));
    final label = tester.getRect(find.text('第15卷\n46.85%'));
    expect(label.top, greaterThan(rect.bottom));
    expect(label.bottom, lessThanOrEqualTo(678 - 34));
    await tester.tap(fab);
    expect(taps, 1);

    offstage.value = true;
    await tester.pumpAndSettle();
    await tester.tapAt(rect.center);
    expect(taps, 1);
    offstage.value = false;
    await tester.pumpAndSettle();

    pose(tester, _innerPortrait);
    await tester.pumpAndSettle();
    expect(find.text('wide'), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    expect(taps, 2);
  });

  testWidgets('系统占用区变高或反复旋转后，续读按钮仍在侧栏且不压工具图标', (tester) async {
    addTearDown(tester.view.reset);
    var continued = 0;
    pose(tester, _innerWithStatus(120));
    await tester.pumpWidget(
      app(
        DuoPageFrame(
          child: Builder(
            builder: (context) => Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: ComicDetailReadingActions(
                      continueLabel: '第135话 · 36/143',
                      onContinue: () => continued++,
                      nextLabel: '第136话',
                      onNext: () {},
                      onBackToTop: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    void expectInSide(double statusHeight) {
      const toolsHeight = 4 + 48.0 * 4;
      for (final icon in [
        Icons.play_arrow,
        Icons.skip_next,
        Icons.arrow_upward_rounded,
      ]) {
        final rect = tester.getRect(find.byIcon(icon));
        expect(rect.left, greaterThanOrEqualTo(867), reason: '$icon');
        expect(rect.top, greaterThanOrEqualTo(statusHeight + toolsHeight));
        expect(rect.bottom, lessThanOrEqualTo(669 - 34));
      }
      expect(tester.takeException(), isNull);
    }

    var taps = 0;
    for (final height in [120.0, 250.0, 300.0, 120.0]) {
      pose(tester, _innerWithStatus(height));
      await tester.pumpAndSettle();
      expectInSide(height);
      await tester.tap(find.byIcon(Icons.play_arrow));
      expect(continued, ++taps);
    }
    // 闭合横持：系统占用区在底部，空闲段在上方；实时活动撑高后仍在侧栏。
    for (final height in [82.0, 150.0]) {
      pose(
        tester,
        DuoDisplay(
          viewSize: const Size(678, 466),
          barEdge: DuoBarEdge.right,
          occlusions: [Rect.fromLTWH(594, 466 - height, 84, height)],
        ),
      );
      await tester.pumpAndSettle();
      final play = tester.getRect(find.byIcon(Icons.play_arrow));
      expect(play.left, greaterThanOrEqualTo(594));
      expect(play.bottom, lessThanOrEqualTo(466 - height));
      await tester.tap(find.byIcon(Icons.play_arrow));
      expect(continued, ++taps);
      expect(tester.takeException(), isNull);
    }

    // 内屏竖持没有侧栏，按钮回到内容区；转回横持必须重新出现在侧栏。
    for (var turn = 0; turn < 2; turn++) {
      pose(tester, _innerPortrait);
      await tester.pumpAndSettle();
      expect(find.text('第135话 · 36/143'), findsOneWidget);
      pose(tester, _innerWithStatus(120));
      await tester.pumpAndSettle();
      expectInSide(120);
    }
  });

  testWidgets('展开、旋转与普通设备之间切换时保留页面状态', (tester) async {
    addTearDown(tester.view.reset);
    pose(tester, _closed);
    await tester.pumpWidget(app(const DuoPageFrame(child: _Counter())));
    await tester.tap(find.byType(TextButton));
    await tester.pump();

    for (final next in [_innerPortrait, _book, _closed]) {
      pose(tester, next);
      await tester.pumpAndSettle();
      expect(find.text('count:1'), findsOneWidget);
    }
  });

  testWidgets('内屏竖持不留侧栏；尺寸不匹配的过期几何被忽略', (tester) async {
    addTearDown(tester.view.reset);
    pose(tester, _innerPortrait);
    const body = SizedBox.expand(key: Key('body'));
    await tester.pumpWidget(app(const DuoPageFrame(child: body)));
    expect(tester.getSize(find.byKey(const Key('body'))).width, 669);

    display.value = _book;
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const Key('body'))).width, 669);
  });

  testWidgets('书本姿态下系统对话框落在折痕一侧', (tester) async {
    addTearDown(tester.view.reset);
    pose(tester, _book);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(content: Text('dialog')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final dialog = tester.getRect(find.text('dialog'));
    expect(dialog.right <= 455.5 || dialog.left >= 495.5, isTrue);
  });

  testWidgets('书本姿态下网格两侧列数相同且卡片不跨折痕', (tester) async {
    addTearDown(tester.view.reset);
    pose(tester, _book);
    await tester.pumpWidget(
      app(
        DuoPageFrame(
          child: Builder(
            builder: (context) => GridView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              gridDelegate: foldAwareGridDelegate(
                context,
                leadingInset: 16,
                maxCrossAxisExtent: 150,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.55,
              ),
              itemCount: 40,
              itemBuilder: (_, i) => SizedBox(key: ValueKey(i)),
            ),
          ),
        ),
      ),
    );
    final first = [
      for (final element in find.byType(SizedBox).evaluate())
        if (element.widget.key is ValueKey<int>)
          tester.getRect(find.byWidget(element.widget)),
    ].where((rect) => rect.top == 0).toList();
    final left = first.where((rect) => rect.right <= 455.6).length;
    final right = first.where((rect) => rect.left >= 495.4).length;
    expect(left, right);
    expect(left + right, first.length);
    expect(first.every((rect) => rect.right <= 867), isTrue);
  });

  test('横持闭合时状态栏在底部，侧栏取上方空间', () {
    final span = DuoSideFrame.freeSpan(
      const Rect.fromLTWH(594, 0, 84, 466),
      const [
        Rect.fromLTWH(611.7, 399.7, 37, 37),
        Rect.fromLTWH(594, 384, 84, 82),
      ],
      const EdgeInsets.only(bottom: 34),
    );
    expect(span, (top: 0.0, bottom: 384.0));
  });

  testWidgets('双栏与居中提示在书本姿态下避开折痕', (tester) async {
    pose(tester, _book);
    display.value = _book;
    addTearDown(tester.view.reset);
    const left = Key('left'), right = Key('right'), center = Key('center');
    await tester.pumpWidget(
      wrapWithApp(
        const DuoPageFrame(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                FoldAwareColumns(
                  left: SizedBox(key: left, height: 10, width: 9999),
                  right: SizedBox(key: right, height: 10, width: 9999),
                ),
                FoldAwareCenter(
                  child: SizedBox(key: center, width: 200, height: 10),
                ),
              ],
            ),
          ),
        ),
        wrapInScaffold: false,
        builder: (context, child) =>
            DuoDisplayRoot(display: display, child: child!),
      ),
    );
    await tester.pumpAndSettle();
    final fold = _book.foldBounds!;
    expect(tester.getRect(find.byKey(left)).left, 16);
    expect(tester.getRect(find.byKey(left)).right, fold.left);
    expect(tester.getRect(find.byKey(right)).left, fold.right);
    expect(tester.getRect(find.byKey(right)).right, 951 - 84 - 16);
    expect(tester.getRect(find.byKey(center)).right, lessThan(fold.left));
  });

  testWidgets('页面工具栏图标竖排在侧栏返回键下方且可点击，内屏竖持回到标题栏', (tester) async {
    pose(tester, _closed);
    display.value = _closed;
    addTearDown(tester.view.reset);
    var taps = 0;
    await tester.pumpWidget(
      wrapWithApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DuoPageFrame(
                  child: Builder(
                    builder: (context) => Scaffold(
                      appBar: AppBar(
                        automaticallyImplyLeading: DuoPageFrame.implyLeading(
                          context,
                        ),
                        actions: DuoPageFrame.actions(context, [
                          IconButton(
                            onPressed: () => taps++,
                            icon: const Icon(Icons.share),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.add),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
        wrapInScaffold: false,
        builder: (context, child) =>
            DuoDisplayRoot(display: display, child: child!),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final back = tester.getRect(find.byType(BackButton));
    final share = tester.getRect(find.byIcon(Icons.share));
    final add = tester.getRect(find.byIcon(Icons.add));
    expect(back.left, greaterThanOrEqualTo(382));
    expect(share.left, greaterThanOrEqualTo(382));
    expect(share.top, greaterThanOrEqualTo(back.bottom));
    expect(add.top, greaterThan(share.bottom));
    await tester.tap(find.byIcon(Icons.share));
    expect(taps, 1);

    pose(tester, _innerPortrait);
    display.value = _innerPortrait;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byIcon(Icons.share)).center.dy,
      closeTo(tester.getRect(find.byIcon(Icons.add)).center.dy, 1),
    );
    await tester.tap(find.byIcon(Icons.share));
    expect(taps, 2);
    expect(tester.takeException(), isNull);
  });

  test('两个 App 分屏时窗口边缘的折痕不算书本姿态', () {
    const left = DuoDisplay(
      viewSize: Size(469, 669),
      foldBounds: Rect.fromLTWH(455.5, 0, 13.5, 669),
      halfOpened: true,
    );
    const right = DuoDisplay(
      viewSize: Size(469, 669),
      foldBounds: Rect.fromLTWH(0, 0, 13.5, 669),
      halfOpened: true,
    );
    expect(left.activeFold, isNull);
    expect(right.activeFold, isNull);
    expect(_book.verticalFold, _book.foldBounds);
  });
}
