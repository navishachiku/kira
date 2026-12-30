import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app_logger.dart';
import 'json_helpers.dart';

/// 系统竖排控件所在的物理侧。
enum DuoBarEdge { left, right }

/// iPhone Duo 的屏幕几何（逻辑像素，坐标系与所在页面一致）。
///
/// 其他设备始终为 [none]，布局保持原样。
@immutable
class DuoDisplay {
  const DuoDisplay({
    this.viewSize = Size.zero,
    this.barEdge,
    this.barRegion,
    this.foldBounds,
    this.halfOpened = false,
    this.occlusions = const [],
    this.hasSideBack = false,
  });

  static const none = DuoDisplay();

  /// 采集几何时的视图尺寸，用来识别折叠/旋转途中过期的数据。
  final Size viewSize;

  /// 系统把状态栏与控件竖排到哪一侧；横排时为 null。
  final DuoBarEdge? barEdge;

  /// 系统给自定义竖排工具栏的版面区域，已避开状态栏与实时活动；
  /// 系统未提供时为 null。
  final Rect? barRegion;

  /// 折痕占用的条带（含边距），仅内屏有值，完全展开时也有。
  final Rect? foldBounds;

  /// 半折（书本 / 笔记本姿态）。
  final bool halfOpened;

  /// 前置摄像头、状态栏等被系统占用的区域。
  final List<Rect> occlusions;

  /// 返回按钮已放进侧栏，页面 AppBar 不再重复显示。
  final bool hasSideBack;

  /// 折痕任一侧窄于此值就不算把窗口分成两半。
  static const _minFoldSide = 120.0;

  /// 需要避让的折痕；完全展开时内容可以跨过折痕，返回 null。
  ///
  /// 两个 App 分屏时折痕落在窗口边缘，窗口本身就在一侧，同样返回 null。
  Rect? get activeFold {
    return halfOpened && foldSplitsView ? foldBounds : null;
  }

  /// 折痕把窗口分成两半；窗口只占一侧（分屏）时为 false。
  bool get foldSplitsView {
    final fold = foldBounds;
    if (fold == null) return false;
    final (before, after) = fold.height > fold.width
        ? (fold.left, viewSize.width - fold.right)
        : (fold.top, viewSize.height - fold.bottom);
    return before >= _minFoldSide && after >= _minFoldSide;
  }

  /// 左右分隔内容的折痕（书本姿态）。
  Rect? get verticalFold {
    final fold = activeFold;
    return fold != null && fold.height > fold.width ? fold : null;
  }

  /// 只有 iPhone Duo 才有折痕、半折状态或竖排控件；普通 iPhone 的前置摄像头
  /// 只会体现在 [occlusions]。
  bool get isFoldable => foldBounds != null || halfOpened || barEdge != null;

  factory DuoDisplay.fromEvent(Object? event) {
    if (event is! Map) return none;
    final json = Map<String, dynamic>.from(event);
    return DuoDisplay(
      viewSize: Size(jsonDouble(json, 'width'), jsonDouble(json, 'height')),
      barEdge: switch (jsonString(json, 'barEdge')) {
        'left' => DuoBarEdge.left,
        'right' => DuoBarEdge.right,
        _ => null,
      },
      barRegion: _rect(jsonMap(json, 'barRegion')),
      foldBounds: _rect(jsonMap(json, 'fold')),
      halfOpened: jsonBool(json, 'halfOpened'),
      occlusions: [
        for (final item in jsonList(json, 'occlusions'))
          if (item is Map) ?_rect(Map<String, dynamic>.from(item)),
      ],
    );
  }

  static Rect? _rect(Map<String, dynamic>? json) {
    if (json == null) return null;
    final rect = Rect.fromLTWH(
      jsonDouble(json, 'x'),
      jsonDouble(json, 'y'),
      jsonDouble(json, 'width'),
      jsonDouble(json, 'height'),
    );
    return rect.isEmpty ? null : rect;
  }

  /// 侧栏框架内部的几何：侧栏已让出，坐标平移到内容区。
  DuoDisplay insideFrame({required Rect content, required bool hasSideBack}) =>
      DuoDisplay(
        viewSize: content.size,
        foldBounds: foldBounds?.shift(-content.topLeft),
        halfOpened: halfOpened,
        hasSideBack: hasSideBack,
      );

  @override
  bool operator ==(Object other) =>
      other is DuoDisplay &&
      other.viewSize == viewSize &&
      other.barEdge == barEdge &&
      other.barRegion == barRegion &&
      other.foldBounds == foldBounds &&
      other.halfOpened == halfOpened &&
      other.hasSideBack == hasSideBack &&
      listEquals(other.occlusions, occlusions);

  @override
  int get hashCode => Object.hash(
    viewSize,
    barEdge,
    barRegion,
    foldBounds,
    halfOpened,
    hasSideBack,
    Object.hashAll(occlusions),
  );
}

/// 接收原生 `DuoDisplayChannel` 推送的几何。
class DuoDisplayService {
  DuoDisplayService._();

  static final instance = DuoDisplayService._();

  static const _channel = EventChannel('io.github.caolib.kira/duo_display');

  final ValueNotifier<DuoDisplay> display = ValueNotifier(DuoDisplay.none);
  StreamSubscription<Object?>? _subscription;

  void start() {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        _subscription != null) {
      return;
    }
    _subscription = _channel.receiveBroadcastStream().listen(
      (event) => display.value = DuoDisplay.fromEvent(event),
      onError: (Object error, StackTrace stack) {
        unawaited(
          AppLogger.instance.recordWarning(
            error,
            stackTrace: stack,
            source: 'duo_display',
          ),
        );
      },
    );
  }
}
