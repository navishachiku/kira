import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/duo_display.dart';
import '../utils/screen_posture.dart';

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

/// 向子树提供 [ScreenPosture]。
class ScreenPostureScope extends InheritedWidget {
  const ScreenPostureScope({
    super.key,
    required this.posture,
    required super.child,
  });

  final ScreenPosture posture;

  static ScreenPosture of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ScreenPostureScope>()
          ?.posture ??
      (MediaQuery.orientationOf(context) == Orientation.landscape
          ? ScreenPosture.landscape
          : ScreenPosture.portrait);

  @override
  bool updateShouldNotify(ScreenPostureScope oldWidget) =>
      oldWidget.posture != posture;
}

/// 应用根部的几何注入点。
///
/// 半折时把折痕写进 `MediaQuery.displayFeatures`，系统对话框、弹层与菜单
/// 会自动落到折痕的一侧。
class DuoDisplayRoot extends StatefulWidget {
  const DuoDisplayRoot({super.key, required this.display, required this.child});

  final ValueNotifier<DuoDisplay> display;
  final Widget child;

  @override
  State<DuoDisplayRoot> createState() => _DuoDisplayRootState();
}

class _DuoDisplayRootState extends State<DuoDisplayRoot> {
  /// 见过一次折痕就能确定机型；合上后系统不再上报折痕，需要记住。
  bool _foldable = false;
  bool _inner = false;

  ScreenPosture _postureOf(
    DuoDisplay display,
    bool stale,
    MediaQueryData media,
  ) {
    final size = media.size;
    final fold = media.displayFeatures.any(
      (feature) =>
          feature.type == DisplayFeatureType.fold ||
          feature.type == DisplayFeatureType.hinge,
    );
    _foldable |= display.isFoldable || fold;
    final landscape = size.width > size.height;
    if (!_foldable && !FoldableDevice.detected.value) {
      return landscape ? ScreenPosture.landscape : ScreenPosture.portrait;
    }
    if (display.foldBounds != null && !display.foldSplitsView) {
      return ScreenPosture.split;
    }
    // 折叠途中几何未同步时沿用上一次的内外屏判断。
    if (!stale) {
      _inner =
          display.foldBounds != null ||
          fold ||
          // Android 部分机型完全展开时不上报折痕，按窗口大小判断。
          FoldableDevice.detected.value && size.shortestSide >= 600;
    }
    return switch ((_inner, landscape)) {
      (true, true) => ScreenPosture.innerLandscape,
      (true, false) => ScreenPosture.innerPortrait,
      (false, true) => ScreenPosture.outerLandscape,
      (false, false) => ScreenPosture.outerPortrait,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.display, FoldableDevice.detected]),
      child: widget.child,
      builder: (context, child) {
        final value = widget.display.value;
        final media = MediaQuery.of(context);
        // 折叠/旋转途中几何与窗口尺寸会短暂不同步，过期数据不参与布局。
        final current =
            (value.viewSize.width - media.size.width).abs() < 1 &&
                (value.viewSize.height - media.size.height).abs() < 1
            ? value
            : DuoDisplay.none;
        final fold = current.activeFold;
        final posture = _postureOf(
          current,
          value != DuoDisplay.none && current == DuoDisplay.none,
          media,
        );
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
          child: ScreenPostureScope(
            posture: posture,
            child: DuoDisplayScope(display: current, child: child!),
          ),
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
class DuoSideFrame extends StatefulWidget {
  const DuoSideFrame({
    super.key,
    required this.child,
    this.side,
    this.sideColor,
    this.hasSideBack = false,
    this.reserveFloating = false,
  });

  final Widget child;
  final Widget? side;
  final Color? sideColor;
  final bool hasSideBack;

  /// [side] 占满侧栏时（主界面导航）为底部的浮动按钮留出位置。
  final bool reserveFloating;

  /// 主界面底部为一颗浮动按钮留出的高度：带说明文字 / 仅图标。
  static const _floatingHeight = 96.0;
  static const _compactFloatingHeight = 64.0;

  /// 详情页浮动按钮组（含间距）占用的高度：带说明文字 / 仅图标。
  static const _floatingGroupHeight = 264.0;
  static const _compactFloatingGroupHeight = 132.0;

  /// 返回键与一颗工具栏图标的高度。
  static const _backHeight = AppSpacing.xs + kMinInteractiveDimension;
  static const _toolHeight = kMinInteractiveDimension;

  /// 空闲段不足此高度时（闭合横持，或通话等实时活动撑高系统占用区），
  /// 浮动按钮只留图标，次要操作收进「更多」菜单。
  static const _roomySpan =
      _backHeight + _floatingGroupHeight + _toolHeight * 3;

  /// 至少放得下返回键、「更多」与仅图标的浮动按钮组。
  static const _minFloatingSpan =
      _backHeight + _compactFloatingGroupHeight + _toolHeight;

  /// 分屏左侧的 App 系统不预留安全区，按另一侧的宽度自行让出。
  static const _minSideWidth = 84.0;

  /// 侧栏里可放控件的竖直区间：以系统的工具栏版面区域为准，
  /// 再与系统占用区取交集兜底。
  static ({double top, double bottom}) _barSpan(
    Rect column,
    DuoDisplay display,
    EdgeInsets padding,
  ) {
    final free = freeSpan(column, display.occlusions, padding);
    final region = display.barRegion;
    if (region == null || !region.overlaps(column)) return free;
    final top = math.max(free.top, region.top);
    final bottom = math.min(free.bottom, region.bottom);
    return bottom - top >= _minFloatingSpan ? (top: top, bottom: bottom) : free;
  }

  @override
  State<DuoSideFrame> createState() => _DuoSideFrameState();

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

class _DuoSideFrameState extends State<DuoSideFrame> {
  final _floatingLink = LayerLink();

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
            DuoSideFrame._minSideWidth,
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
        : DuoSideFrame._barSpan(column, display, media.viewPadding);

    final span = free.bottom - free.top;
    final hostsFloating = edge != null && span >= DuoSideFrame._minFloatingSpan;
    final roomy = span >= DuoSideFrame._roomySpan;
    final side = widget.side ?? const SizedBox.expand();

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
                      hasSideBack: widget.hasSideBack,
                    ),
              child: _DuoFloatingSlot(
                link: hostsFloating ? _floatingLink : null,
                width: sideWidth,
                compact: !roomy,
                span: span,
                // 嵌在主界面里的页面沿用外层侧栏。
                parent: edge == null
                    ? context
                          .dependOnInheritedWidgetOfExactType<
                            _DuoFloatingSlot
                          >()
                    : null,
                child: widget.child,
              ),
            ),
          ),
        ),
        if (edge != null)
          Positioned.fromRect(
            rect: column,
            child: Material(
              color:
                  widget.sideColor ?? Theme.of(context).scaffoldBackgroundColor,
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
                  child: hostsFloating
                      ? Column(
                          children: [
                            Expanded(child: side),
                            if (widget.reserveFloating)
                              SizedBox(
                                height: roomy
                                    ? DuoSideFrame._floatingHeight
                                    : DuoSideFrame._compactFloatingHeight,
                              ),
                            CompositedTransformTarget(
                              link: _floatingLink,
                              child: const SizedBox(
                                height: AppSpacing.sm,
                                width: double.infinity,
                              ),
                            ),
                          ],
                        )
                      : side,
                ),
              ),
            ),
          ),
      ],
    );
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
  ///
  /// 侧栏放不下时与系统工具栏一致：从最下面的图标开始收进「更多」菜单，
  /// 返回键不收。[hasFloating] 表示页面另有浮动按钮，要为它留出位置。
  static List<Widget> actions(
    BuildContext context,
    List<Widget> children, {
    bool hasFloating = false,
  }) {
    final link = context
        .dependOnInheritedWidgetOfExactType<_DuoSideSlot>()
        ?.link;
    if (link == null || implyLeading(context) || children.isEmpty) {
      return children;
    }
    return [
      _DuoSideActions(
        link: link,
        reserved:
            DuoSideFrame._backHeight +
            (!hasFloating
                ? 0
                : DuoSideFloating.isCompact(context)
                ? DuoSideFrame._compactFloatingGroupHeight
                : DuoSideFrame._floatingGroupHeight),
        children: children,
      ),
    ];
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
      reserved: AppSpacing.xs,
      pinned: 1,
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
  const _DuoSideActions({
    required this.link,
    required this.reserved,
    required this.children,
    this.pinned = 0,
  });

  final LayerLink link;

  /// 侧栏里返回键与浮动按钮占用的高度。
  final double reserved;

  /// 最前面不收进菜单的图标数（返回键）。
  final int pinned;
  final List<Widget> children;

  @override
  State<_DuoSideActions> createState() => _DuoSideActionsState();
}

class _DuoSideActionsState extends State<_DuoSideActions> {
  final _portal = OverlayPortalController()..show();

  List<Widget> _fit(BuildContext context) {
    final span =
        context.dependOnInheritedWidgetOfExactType<_DuoFloatingSlot>()?.span ??
        double.infinity;
    final room = (span - widget.reserved) / DuoSideFrame._toolHeight;
    final children = widget.children;
    if (children.length <= room) return children;
    final visible = [...children];
    final overflow = <IconButton>[];
    // 「更多」自己占一格；带自有菜单等非图标按钮的控件留在原位。
    for (
      var i = children.length - 1;
      i >= widget.pinned && visible.length + 1 > room;
      i--
    ) {
      if (children[i] case final IconButton button
          when button.tooltip != null) {
        visible.removeAt(i);
        overflow.insert(0, button);
      }
    }
    // 只收一个时换成「更多」并不省位置。
    if (overflow.length < 2) return children;
    return [...visible, _DuoOverflowMenu(items: overflow)];
  }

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
        child: Column(mainAxisSize: MainAxisSize.min, children: _fit(context)),
      ),
    ),
    child: const SizedBox.shrink(),
  );
}

/// 侧栏放不下的工具栏操作：图标加名称，点开后与原按钮行为一致。
class _DuoOverflowMenu extends StatelessWidget {
  const _DuoOverflowMenu({required this.items});

  final List<IconButton> items;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    icon: const Icon(Icons.more_horiz),
    tooltip: AppLocalizations.of(context)!.moreButton,
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      for (final item in items)
        PopupMenuItem(
          value: item.onPressed,
          enabled: item.onPressed != null,
          child: Row(
            children: [
              item.icon,
              const SizedBox(width: AppSpacing.md),
              Flexible(child: Text(item.tooltip!)),
            ],
          ),
        ),
    ],
  );
}

class _DuoFloatingSlot extends InheritedWidget {
  _DuoFloatingSlot({
    required LayerLink? link,
    required double width,
    required bool compact,
    required double span,
    required _DuoFloatingSlot? parent,
    required super.child,
  }) : link = parent?.link ?? link,
       width = parent?.width ?? width,
       compact = parent?.compact ?? compact,
       span = parent?.span ?? span;

  final LayerLink? link;
  final double width;

  /// 侧栏高度紧张，按钮只留图标。
  final bool compact;

  /// 侧栏空闲段高度。
  final double span;

  @override
  bool updateShouldNotify(_DuoFloatingSlot oldWidget) =>
      oldWidget.link != link ||
      oldWidget.width != width ||
      oldWidget.compact != compact ||
      oldWidget.span != span;
}

/// 浮动按钮：iPhone Duo 有侧栏时放到侧栏底部，不遮挡内容；其余情况原样渲染。
///
/// 一个页面只包一层，多个按钮先在 [child] 里排好再整体传入。
class DuoSideFloating extends StatefulWidget {
  const DuoSideFloating({super.key, required this.child});

  final Widget child;

  /// 当前是否渲染在侧栏里；宽按钮据此换成窄版。
  static bool isInSide(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DuoFloatingHost>() != null;

  /// 页面的浮动按钮在侧栏里且高度紧张：次要操作应改放工具栏，
  /// 由工具栏收进「更多」菜单。
  static bool isCompact(BuildContext context) {
    final slot = context.dependOnInheritedWidgetOfExactType<_DuoFloatingSlot>();
    return slot != null && slot.link != null && slot.compact;
  }

  @override
  State<DuoSideFloating> createState() => _DuoSideFloatingState();
}

class _DuoSideFloatingState extends State<DuoSideFloating> {
  var _portal = OverlayPortalController()..show();
  final _placeholderLink = LayerLink();

  @override
  Widget build(BuildContext context) {
    final slot = context.dependOnInheritedWidgetOfExactType<_DuoFloatingSlot>();
    final link = slot?.link;
    if (slot == null || link == null || DuoSideFloating.isInSide(context)) {
      // OverlayPortal 卸载后控制器回到隐藏状态，转回侧栏时需要新的控制器。
      _portal = OverlayPortalController()..show();
      return widget.child;
    }
    return OverlayPortal(
      controller: _portal,
      // 主界面分支的 Overlay 只覆盖内容区，侧栏里的按钮要挂到根 Overlay 才能点到。
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (context) => Align(
        alignment: Alignment.topLeft,
        // 根 Overlay 不受分支 Offstage、标签页保活影响：占位没有被绘制
        // （页面已切走）时，外层 follower 断开，按钮随之隐藏且不可点。
        child: CompositedTransformFollower(
          link: _placeholderLink,
          showWhenUnlinked: false,
          child: CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            child: SizedBox(
              width: slot.width,
              child: _DuoFloatingHost(
                compact: slot.compact,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [widget.child],
                ),
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _placeholderLink,
        child: const SizedBox.shrink(),
      ),
    );
  }
}

class _DuoFloatingHost extends InheritedWidget {
  const _DuoFloatingHost({required this.compact, required super.child});

  final bool compact;

  @override
  bool updateShouldNotify(_DuoFloatingHost oldWidget) =>
      oldWidget.compact != compact;
}

/// 带文字的浮动按钮在侧栏里的窄版：图标按钮加最多两行小字，
/// 侧栏高度紧张时只留图标；其他位置用 [extended]。
class DuoFloatingLabel extends StatelessWidget {
  const DuoFloatingLabel({
    super.key,
    required this.extended,
    required this.icon,
    required this.label,
    required this.heroTag,
    required this.onPressed,
    this.tooltip,
  });

  final Widget extended;
  final Widget icon;
  final String label;
  final Object heroTag;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<_DuoFloatingHost>();
    if (host == null) return extended;
    final button = FloatingActionButton(
      heroTag: heroTag,
      tooltip: tooltip ?? label,
      onPressed: onPressed,
      child: icon,
    );
    if (host.compact) return button;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(height: AppSpacing.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: ExcludeSemantics(
            child: Text(
              // 「卷名 · 百分比」分两行，窄栏里不截掉进度。
              label.replaceAll(' · ', '\n'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppTypography.meta(Theme.of(context).textTheme),
            ),
          ),
        ),
      ],
    );
  }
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
