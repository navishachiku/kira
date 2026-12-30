import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'duo_display_scope.dart';

/// 封面网格代理：书本姿态下折痕两侧列数相同，卡片不跨折痕；
/// 其余情况等同 [SliverGridDelegateWithMaxCrossAxisExtent]。
///
/// [leadingInset] 是网格左边缘到页面内容区左边缘的距离。
SliverGridDelegate foldAwareGridDelegate(
  BuildContext context, {
  required double leadingInset,
  required double maxCrossAxisExtent,
  double mainAxisSpacing = 0,
  double crossAxisSpacing = 0,
  double childAspectRatio = 1,
}) => FoldAwareGridDelegate(
  fold: DuoDisplayScope.of(context).verticalFold?.translate(-leadingInset, 0),
  maxCrossAxisExtent: maxCrossAxisExtent,
  mainAxisSpacing: mainAxisSpacing,
  crossAxisSpacing: crossAxisSpacing,
  childAspectRatio: childAspectRatio,
);

class FoldAwareGridDelegate extends SliverGridDelegateWithMaxCrossAxisExtent {
  const FoldAwareGridDelegate({
    required this.fold,
    required super.maxCrossAxisExtent,
    super.mainAxisSpacing,
    super.crossAxisSpacing,
    super.childAspectRatio,
  });

  /// 折痕在网格坐标系内的位置。
  final Rect? fold;

  // 两侧卡片等宽，按较窄一侧定尺寸。
  double _sideWidth(double width) => math.min(fold!.left, width - fold!.right);

  int _columnsPerSide(double width) => math.max(
    1,
    (_sideWidth(width) / (maxCrossAxisExtent + crossAxisSpacing)).ceil(),
  );

  /// 网格总宽为 [width] 时单张卡片的宽度；仅在 [fold] 非空时可用。
  double foldTileWidth(double width) {
    final columns = _columnsPerSide(width);
    return math.max(
      0,
      (_sideWidth(width) - crossAxisSpacing * (columns - 1)) / columns,
    );
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final fold = this.fold;
    final width = constraints.crossAxisExtent;
    if (fold == null || fold.left <= 0 || fold.right >= width) {
      return super.getLayout(constraints);
    }
    final tileWidth = foldTileWidth(width);
    return _FoldGridLayout(
      columnsPerSide: _columnsPerSide(width),
      tileWidth: tileWidth,
      tileHeight: tileWidth / childAspectRatio,
      crossStride: tileWidth + crossAxisSpacing,
      mainSpacing: mainAxisSpacing,
      rightStart: fold.right,
    );
  }

  @override
  bool shouldRelayout(FoldAwareGridDelegate oldDelegate) =>
      oldDelegate.fold != fold || super.shouldRelayout(oldDelegate);
}

class _FoldGridLayout extends SliverGridLayout {
  const _FoldGridLayout({
    required this.columnsPerSide,
    required this.tileWidth,
    required this.tileHeight,
    required this.crossStride,
    required this.mainSpacing,
    required this.rightStart,
  });

  final int columnsPerSide;
  final double tileWidth;
  final double tileHeight;
  final double crossStride;
  final double mainSpacing;
  final double rightStart;

  int get _columns => columnsPerSide * 2;
  double get _mainStride => tileHeight + mainSpacing;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      _mainStride > 0 ? _columns * (scrollOffset ~/ _mainStride) : 0;

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) => _mainStride > 0
      ? math.max(0, _columns * (scrollOffset / _mainStride).ceil() - 1)
      : 0;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final column = index % _columns;
    return SliverGridGeometry(
      scrollOffset: (index ~/ _columns) * _mainStride,
      crossAxisOffset: column < columnsPerSide
          ? column * crossStride
          : rightStart + (column - columnsPerSide) * crossStride,
      mainAxisExtent: tileHeight,
      crossAxisExtent: tileWidth,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) => childCount == 0
      ? 0
      : ((childCount - 1) ~/ _columns + 1) * _mainStride - mainSpacing;
}
