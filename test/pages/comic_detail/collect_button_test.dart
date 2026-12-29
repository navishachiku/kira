import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kira/pages/comic_detail/collect_button.dart';

import '../../test_helpers.dart';

void main() {
  testWidgets('收藏前后文字与尺寸不变，用爱心和底色区分状态', (tester) async {
    var taps = 0;
    Future<(Size, Color?)> show(bool collected) async {
      await tester.pumpWidget(
        wrapWithApp(
          Center(
            // iPhone Duo 内屏横持时左栏里每颗按钮的宽度。
            child: SizedBox(
              width: 86,
              child: ComicCollectButton(
                collected: collected,
                onPressed: () => taps++,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('收藏'), findsOneWidget);
      expect(
        find.byIcon(collected ? Icons.favorite : Icons.favorite_border),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      final button = find.byType(ComicCollectButton);
      await tester.tap(button);
      final material = tester.widget<Material>(
        find.descendant(of: button, matching: find.byType(Material)).first,
      );
      return (tester.getSize(button), material.color);
    }

    final off = await show(false);
    final on = await show(true);
    expect(on.$1, off.$1);
    expect(on.$2, isNot(off.$2));
    expect(find.bySemanticsLabel('已收藏'), findsOneWidget);
    expect(taps, 2);
  });
}
