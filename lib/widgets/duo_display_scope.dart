import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../utils/duo_display.dart';

/// 向子树提供 [DuoDisplay]。
class DuoDisplayScope extends InheritedWidget {
  const DuoDisplayScope({
    super.key,
    required this.display,
    required super.child,
  });

  final DuoDisplay display;

  static DuoDisplay of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DuoDisplayScope>()?.display ??
      DuoDisplay.none;

  @override
  bool updateShouldNotify(DuoDisplayScope oldWidget) =>
      oldWidget.display != display;
}

/// 应用根部的几何注入点。
///
/// 半折时把折痕写进 `MediaQuery.displayFeatures`，系统对话框、弹层与菜单
/// 会自动落到折痕的一侧。
class DuoDisplayRoot extends StatelessWidget {
  const DuoDisplayRoot({super.key, required this.display, required this.child});

  final ValueNotifier<DuoDisplay> display;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DuoDisplay>(
      valueListenable: display,
      child: child,
      builder: (context, value, child) {
        final media = MediaQuery.of(context);
        // 折叠/旋转途中几何与窗口尺寸会短暂不同步，过期数据不参与布局。
        final current =
            (value.viewSize.width - media.size.width).abs() < 1 &&
                (value.viewSize.height - media.size.height).abs() < 1
            ? value
            : DuoDisplay.none;
        final fold = current.activeFold;
        return MediaQuery(
          data: fold == null
              ? media
              : media.copyWith(
                  displayFeatures: [
                    ...media.displayFeatures,
                    DisplayFeature(
                      bounds: fold,
                      type: DisplayFeatureType.fold,
                      state: DisplayFeatureState.postureHalfOpened,
                    ),
                  ],
                ),
          child: DuoDisplayScope(display: current, child: child!),
        );
      },
    );
  }
}

/// iPhone Duo 竖排控件的页面框架：内容避开侧栏，[side] 放在侧栏里
/// 不与状态栏、摄像头重叠的最长一段。
///
/// 控件横排（内屏竖持）或其他设备上只渲染 [child]。各姿态保持同一树结构，
/// 折叠时页面状态不丢失。
class DuoSideFrame extends StatelessWidget {
  const DuoSideFrame({
    super.key,
    required this.child,
    this.side,
    this.sideColor,
    this.hasSideBack = false,
  });

  final Widget child;
  final Widget? side;
  final Color? sideColor;
  final bool hasSideBack;

  /// 分屏左侧的 App 系统不预留安全区，按另一侧的宽度自行让出。
  static const _minSideWidth = 84.0;

  @override
  Widget build(BuildContext context) {
    final display = DuoDisplayScope.of(context);
    final media = MediaQuery.of(context);
    final edge = display.barEdge;
    final size = media.size;
    final onLeft = edge == DuoBarEdge.left;
    final sideWidth = edge == null
        ? 0.0
        : math.max(
            _minSideWidth,
            onLeft ? media.viewPadding.left : media.viewPadding.right,
          );
    final content = Rect.fromLTRB(
      onLeft ? sideWidth : 0,
      0,
      size.width - (onLeft ? 0 : sideWidth),
      size.height,
    );
    final column = Rect.fromLTRB(
      onLeft ? 0 : content.right,
      0,
      onLeft ? sideWidth : size.width,
      size.height,
    );
    final free = edge == null
        ? (top: 0.0, bottom: size.height)
        : freeSpan(column, display.occlusions, media.viewPadding);

    return Stack(
      children: [
        Positioned.fill(
          left: content.left,
          right: size.width - content.right,
          child: MediaQuery(
            data: edge == null
                ? media
                : media
                      .copyWith(size: content.size)
                      .removePadding(removeLeft: onLeft, removeRight: !onLeft)
                      .removeViewPadding(
                        removeLeft: onLeft,
                        removeRight: !onLeft,
                      ),
            child: DuoDisplayScope(
              display: edge == null
                  ? display
                  : display.insideFrame(
                      content: content,
                      hasSideBack: hasSideBack,
                    ),
              child: child,
            ),
          ),
        ),
        if (edge != null)
          Positioned.fromRect(
            rect: column,
            child: Material(
              color: sideColor ?? Theme.of(context).scaffoldBackgroundColor,
              child: Padding(
                padding: EdgeInsets.only(
                  top: free.top,
                  bottom: size.height - free.bottom,
                ),
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: true,
                  removeTop: true,
                  removeRight: true,
                  removeBottom: true,
                  child: side ?? const SizedBox.expand(),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// [column] 内未被 [occlusions] 与上下安全区占用的最长竖直区间。
  @visibleForTesting
  static ({double top, double bottom}) freeSpan(
    Rect column,
    List<Rect> occlusions,
    EdgeInsets padding,
  ) {
    final end = column.bottom - padding.bottom;
    final blocked = [
      for (final area in occlusions)
        if (area.overlaps(column)) area,
    ]..sort((a, b) => a.top.compareTo(b.top));
    var cursor = column.top + padding.top;
    var best = (top: cursor, bottom: cursor);
    void consider(double bottom) {
      if (bottom - cursor > best.bottom - best.top) {
        best = (top: cursor, bottom: bottom);
      }
    }

    for (final area in blocked) {
      consider(math.min(area.top, end));
      cursor = math.max(cursor, area.bottom);
    }
    consider(end);
    return best;
  }
}

/// 顶层页面的 Duo 框架：返回按钮固定在侧栏顶部，工具栏图标竖排在它下面。
class DuoPageFrame extends StatefulWidget {
  const DuoPageFrame({
    super.key,
    required this.child,
    this.showBack = true,
    this.sideColor,
  });

  final Widget child;
  final bool showBack;
  final Color? sideColor;

  /// 传给 `AppBar.automaticallyImplyLeading`：返回按钮已在侧栏时不重复显示。
  static bool implyLeading(BuildContext context) =>
      !DuoDisplayScope.of(context).hasSideBack;

  /// 传给 `AppBar.actions`：侧栏可用时把图标按钮竖排进侧栏，其余情况原样返回。
  ///
  /// 只用于图标按钮；分段选择、文字按钮等宽控件留在横向标题栏。
  static List<Widget> actions(BuildContext context, List<Widget> children) {
    final link = context
        .dependOnInheritedWidgetOfExactType<_DuoSideSlot>()
        ?.link;
    if (link == null || implyLeading(context) || children.isEmpty) {
      return children;
    }
    return [_DuoSideActions(link: link, children: children)];
  }

  /// 沉浸页面（[showBack] 为 false）自带的工具栏图标，含返回键：有侧栏时
  /// 返回竖排进侧栏的控件，没有侧栏时返回 null，由页面照常横排。
  static Widget? immersiveActions(
    BuildContext context, {
    required bool visible,
    required List<Widget> children,
  }) {
    final slot = context.dependOnInheritedWidgetOfExactType<_DuoSideSlot>();
    if (slot == null || !slot.hasSide) return null;
    return _DuoSideActions(
      link: slot.link,
      children: visible ? children : const [],
    );
  }

  @override
  State<DuoPageFrame> createState() => _DuoPageFrameState();
}

class _DuoPageFrameState extends State<DuoPageFrame> {
  final _actionsLink = LayerLink();

  @override
  Widget build(BuildContext context) {
    final back =
        widget.showBack &&
        (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    return DuoSideFrame(
      sideColor: widget.sideColor,
      hasSideBack: back,
      side: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (back) const BackButton(),
              CompositedTransformTarget(
                link: _actionsLink,
                child: const SizedBox(width: kMinInteractiveDimension),
              ),
            ],
          ),
        ),
      ),
      child: _DuoSideSlot(
        link: _actionsLink,
        hasSide: DuoDisplayScope.of(context).barEdge != null,
        child: widget.child,
      ),
    );
  }
}

class _DuoSideSlot extends InheritedWidget {
  const _DuoSideSlot({
    required this.link,
    required this.hasSide,
    required super.child,
  });

  final LayerLink link;
  final bool hasSide;

  @override
  bool updateShouldNotify(_DuoSideSlot oldWidget) =>
      oldWidget.link != link || oldWidget.hasSide != hasSide;
}

/// 占位在 AppBar 里、实际画到侧栏返回按钮下方的图标列。
///
/// 按钮仍属于页面的 AppBar 子树，主题与状态照常继承；随页面转场一起移动。
class _DuoSideActions extends StatefulWidget {
  const _DuoSideActions({required this.link, required this.children});

  final LayerLink link;
  final List<Widget> children;

  @override
  State<_DuoSideActions> createState() => _DuoSideActionsState();
}

class _DuoSideActionsState extends State<_DuoSideActions> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) => Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: widget.link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topCenter,
        followerAnchor: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: widget.children,
        ),
      ),
    ),
    child: const SizedBox.shrink(),
  );
}

/// 书本姿态下把横向控件条（滑杆、按钮行）收在折痕左侧，其余情况原样渲染。
class FoldAwareBar extends StatelessWidget {
  const FoldAwareBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final display = DuoDisplayScope.of(context);
    final fold = display.verticalFold;
    return Padding(
      padding: EdgeInsets.only(
        right: fold == null ? 0 : display.viewSize.width - fold.left,
      ),
      child: child,
    );
  }
}

/// 左右分栏之间的分隔：书本姿态下留出整条折痕，平时是 1px 分隔线。
class TwoPaneDivider extends StatelessWidget {
  const TwoPaneDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final fold = DuoDisplayScope.of(context).verticalFold;
    if (fold != null) return SizedBox(width: fold.width);
    return VerticalDivider(
      width: 1,
      thickness: 1,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: 0.6),
    );
  }
}

/// 等宽双栏：书本姿态下以折痕为界、控件不压折痕，其余情况按 [spacing] 均分。
///
/// 用于在页面内容区里水平居中的内容（左右留白相等）。
class FoldAwareColumns extends StatelessWidget {
  const FoldAwareColumns({
    super.key,
    required this.left,
    required this.right,
    this.spacing = AppSpacing.md,
  });

  final Widget left;
  final Widget right;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final fold = DuoDisplayScope.of(context).verticalFold;
    final pageWidth = MediaQuery.sizeOf(context).width;
    return LayoutBuilder(
      builder: (context, constraints) {
        final leading = (pageWidth - constraints.maxWidth) / 2;
        final leftWidth = fold == null
            ? (constraints.maxWidth - spacing) / 2
            : fold.left - leading;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: leftWidth, child: left),
            SizedBox(width: fold?.width ?? spacing),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

/// 居中的状态提示：书本姿态下移到折痕左侧居中，文字与按钮不压折痕。
class FoldAwareCenter extends StatelessWidget {
  const FoldAwareCenter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = DuoDisplayScope.of(context).verticalFold;
    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: EdgeInsets.only(right: fold == null ? 0 : width - fold.left),
      child: Center(child: child),
    );
  }
}
