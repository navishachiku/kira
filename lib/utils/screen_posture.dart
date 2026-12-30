import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_logger.dart';
import 'app_platform.dart';

/// 设备当前以哪块屏幕、哪个方向显示应用。
enum ScreenPosture {
  /// 折叠设备的内屏与外屏。
  innerPortrait,
  innerLandscape,
  outerPortrait,
  outerLandscape,

  /// 没有内外屏之分的设备：直板手机、平板与桌面。
  portrait,
  landscape,

  /// 折叠设备内屏左右分屏，窗口只占一侧。
  split;

  static const foldable = [
    innerPortrait,
    innerLandscape,
    outerPortrait,
    outerLandscape,
  ];
  static const single = [portrait, landscape];
}

/// 当前设备是否为折叠设备。
///
/// Android 在外屏上不会上报折痕，需要向系统查询铰链传感器；iPhone Duo 由
/// 屏幕几何识别，见 `DuoDisplayRoot`。
class FoldableDevice {
  FoldableDevice._();

  static const _channel = MethodChannel('io.github.caolib.kira/display_mode');

  static final ValueNotifier<bool> detected = ValueNotifier(false);

  static Future<void> detect() async {
    if (!AppPlatform.isAndroid) return;
    try {
      detected.value =
          await _channel.invokeMethod<bool>('hasHinge') ?? detected.value;
    } catch (error, stack) {
      await AppLogger.instance.recordWarning(
        error,
        stackTrace: stack,
        source: 'foldable_device',
      );
    }
  }
}
