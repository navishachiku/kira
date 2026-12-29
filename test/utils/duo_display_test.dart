import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kira/utils/double_page_layout.dart';
import 'package:kira/utils/duo_display.dart';

void main() {
  test('书本姿态解析折痕与控件侧', () {
    final display = DuoDisplay.fromEvent(const <Object?, Object?>{
      'width': 951.0,
      'height': 669.0,
      'halfOpened': true,
      'barEdge': 'right',
      'fold': {'x': 455.5, 'y': 0.0, 'width': 40.0, 'height': 669.0},
      'barRegion': {'x': 867, 'y': 120, 'width': 84, 'height': 515},
      'occlusions': [
        {'x': 867.0, 'y': 0.0, 'width': 84.0, 'height': 120.0},
      ],
    });

    expect(display.viewSize, const Size(951, 669));
    expect(display.barEdge, DuoBarEdge.right);
    expect(display.verticalFold, const Rect.fromLTWH(455.5, 0, 40, 669));
    expect(display.barRegion, const Rect.fromLTWH(867, 120, 84, 515));
    expect(display.occlusions, [const Rect.fromLTWH(867, 0, 84, 120)]);
  });

  test('完全展开与竖持半折都不左右分隔内容', () {
    const fold = Rect.fromLTWH(455.5, 0, 40, 669);
    expect(const DuoDisplay(foldBounds: fold).activeFold, isNull);

    const laptop = DuoDisplay(
      viewSize: Size(669, 951),
      foldBounds: Rect.fromLTWH(0, 455.5, 669, 40),
      halfOpened: true,
    );
    expect(laptop.activeFold, isNotNull);
    expect(laptop.verticalFold, isNull);
  });

  test('异常数据回退为普通设备', () {
    expect(DuoDisplay.fromEvent(null), DuoDisplay.none);
    expect(DuoDisplay.fromEvent('bad'), DuoDisplay.none);
    final partial = DuoDisplay.fromEvent(const <Object?, Object?>{
      'barEdge': 3,
      'fold': 'x',
      'occlusions': [1, null],
    });
    expect(partial, DuoDisplay.none);
  });

  test('双页跨页的书脊对准折痕，左右页等高且不压折痕', () {
    const fold = Rect.fromLTWH(455.5, 0, 40, 669);
    final layout = DoublePageFoldLayout.fit(
      viewport: const Size(867, 669),
      fold: fold,
      leftAspect: 0.7,
      rightAspect: 0.7,
    )!;
    final pageWidth = layout.bounds.height * 0.7;

    expect(layout.gutter, 40);
    expect(layout.bounds.left + pageWidth, closeTo(fold.left, 0.01));
    expect(layout.bounds.right - pageWidth, closeTo(fold.right, 0.01));
    expect(layout.bounds.left, greaterThanOrEqualTo(0));
    expect(layout.bounds.right, lessThanOrEqualTo(867.01));
    expect(layout.bounds.height, lessThanOrEqualTo(669));
  });
}
