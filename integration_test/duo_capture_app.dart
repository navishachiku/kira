import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:kira/main.dart';
import 'package:kira/models/user_manager.dart';
import 'package:kira/routing/app_router.dart';
import 'package:kira/utils/duo_display.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// iPhone Duo 截图验收入口：正式启动流程 + 离线示例数据，不访问任何外部网络。
///
/// 由 `scripts/duo_capture.sh` 在 CI 模拟器里启动，通过本机 HTTP 端口切换页面；
/// 不属于发布产物。`DUO_PREVIEW=true` 时可在桌面端套用模拟几何先行预览，
/// 该模式的画面不代表真机或模拟器结果。
const _controlPort = int.fromEnvironment('DUO_PORT', defaultValue: 47127);
const _preview = bool.fromEnvironment('DUO_PREVIEW');

Future<void> main() async {
  if (_preview) debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  _CaptureBinding();
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    _controlPort,
  );
  server.listen((request) => unawaited(_handle(request)));
  await _seedPreferences();
  await HttpOverrides.runWithHttpOverrides(startKira, _FixtureOverrides());
}

Future<void> _seedPreferences() async {
  final prefs = await SharedPreferences.getInstance();
  const values = <String, Object>{
    'disclaimer_accepted': true,
    'startup_notice_state_v1': 'hidden',
    'auto_check_update': false,
    'auto_check_update_frequency': 'never',
    'remote_notice_enabled': false,
    'copy_auto_update': false,
    'network_auto_test_enabled': false,
    'backup_auto_enabled': false,
    'auto_check_clipboard_shared_links': false,
    'app_font_family': '',
  };
  for (final MapEntry(:key, :value) in values.entries) {
    if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is String) {
      await prefs.setString(key, value);
    }
  }
}

/// 所有 HTTP(S) 连接都改接到本进程的示例数据服务。
class _FixtureOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (_, _, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, _controlPort);
}

class _CaptureBinding extends WidgetsFlutterBinding {
  @override
  Widget wrapWithDefaultView(Widget rootWidget) => super.wrapWithDefaultView(
    _preview ? _PreviewFrame(child: rootWidget) : rootWidget,
  );
}

Future<void> _handle(HttpRequest request) async {
  final response = request.response;
  final path = request.uri.path;
  try {
    if (path == '/__scene') {
      final error = await _openScene(request.uri.queryParameters['name'] ?? '');
      response.statusCode = error == null ? 200 : 500;
      response.write(error ?? 'ok');
    } else if (path == '/__state') {
      final display = DuoDisplayService.instance.display.value;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'location': _router?.state.uri.toString(),
          'viewSize': '${display.viewSize}',
          'barEdge': display.barEdge?.name,
          'fold': display.foldBounds?.toString(),
          'halfOpened': display.halfOpened,
          'occlusions': [for (final r in display.occlusions) '$r'],
        }),
      );
    } else if (path == '/__preview' && _preview) {
      _previewPose.value = _poses[request.uri.queryParameters['pose']]!;
      response.write('ok');
    } else if (path == '/__tap' && _preview) {
      _tapCenter();
    } else if (path == '/__shot' && _preview) {
      response.headers.contentType = ContentType('image', 'png');
      response.add(await _previewShot());
    } else if (path.startsWith('/cover/') || path.startsWith('/page/')) {
      final segments = request.uri.pathSegments;
      final number = int.tryParse(segments.last.split('.').first) ?? 1;
      response.headers.contentType = ContentType('image', 'png');
      response.add(await _image(number, page: segments.first == 'page'));
    } else {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode({'code': 200, 'results': _fixture(path)}));
    }
  } catch (error, stack) {
    stderr.writeln('duo_capture: $path failed: $error\n$stack');
    response.statusCode = 500;
    response.write('$error');
  } finally {
    await response.close();
  }
}

// ---------------------------------------------------------------- 页面切换

GoRouter? get _router {
  final context = _navigatorContext;
  return context == null ? null : GoRouter.maybeOf(context);
}

BuildContext? get _navigatorContext {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    if (element.widget is Navigator) {
      // GoRouter 的 InheritedWidget 在根 Navigator 之内，取它下面的节点。
      element.visitChildren((child) => found ??= child);
      return;
    }
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

void _tapCenter() {
  final position = DuoDisplayService.instance.display.value.viewSize.center(
    Offset.zero,
  );
  GestureBinding.instance
    ..handlePointerEvent(PointerDownEvent(pointer: 9, position: position))
    ..handlePointerEvent(PointerUpEvent(pointer: 9, position: position));
}

Future<String?> _openScene(String scene) async {
  final router = _router;
  final navigator = router?.routerDelegate.navigatorKey.currentState;
  if (router == null || navigator == null) return 'router not ready';
  navigator.popUntil((route) => route is! PopupRoute);
  final (base, extra) = switch (scene) {
    'home' => ('/', null),
    'search' => ('/search', null),
    'bookshelf' => ('/bookshelf', null),
    'profile' => ('/profile', null),
    _ => ('/', null),
  };
  router.go(base, extra: extra);
  if (scene.startsWith('reader')) {
    final reader = UserManager().reader;
    await reader.setMode(scene == 'reader-scroll' ? 0 : 1);
    await reader.setScrollDirection(scene == 'reader-scroll' ? 2 : 0);
    await reader.setDoublePage(scene == 'reader-double');
  }
  await Future<void>.delayed(const Duration(milliseconds: 400));
  if (!navigator.mounted) return 'navigator was replaced';
  void push(String location, {Object? extra}) =>
      unawaited(router.push(location, extra: extra));
  switch (scene) {
    case 'home' || 'search' || 'bookshelf' || 'profile':
      break;
    case 'ranking':
      push('/ranking');
    case 'detail':
      push('/comic/sample-1');
    case 'settings':
      push('/general');
    case 'dialog':
      unawaited(
        showDialog<void>(
          context: navigator.context,
          builder: (context) => AlertDialog(
            title: const Text('示例对话框'),
            content: const Text('半折时对话框应完整落在折痕的一侧。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('确定'),
              ),
            ],
          ),
        ),
      );
    case 'reader' || 'reader-double' || 'reader-scroll' || 'reader-toolbar':
      push(
        '/reader/sample-1/chapter-1',
        extra: const ReaderExtra(
          comicName: '示例漫画 1',
          chapterName: '第 1 话',
          initialPage: 2,
        ),
      );
      if (scene == 'reader-toolbar') {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        _tapCenter();
      }
    default:
      return 'unknown scene: $scene';
  }
  return null;
}

// ---------------------------------------------------------------- 示例数据

Map<String, dynamic> _comic(int n) => {
  'uuid': 'comic-$n',
  'name': '示例漫画 $n',
  'path_word': 'sample-$n',
  'cover': 'https://kira.invalid/cover/$n.png',
  'popular': 120000 - n * 3100,
  'author': [
    {'name': '示例作者 ${n % 5 + 1}', 'path_word': 'author-${n % 5 + 1}'},
  ],
  'theme': [
    {'name': '冒险', 'path_word': 'maoxian'},
    {'name': '日常', 'path_word': 'richang'},
  ],
  'datetime_updated': '2026-12-01',
  'brief': '这是用于版面验收的示例简介，内容为自动生成，不对应任何真实作品。',
  'status': {'value': 0, 'display': '连载中'},
  'region': {'value': 0, 'display': '日本'},
  'last_chapter': {'uuid': 'chapter-24', 'name': '第 24 话'},
};

Map<String, dynamic> _chapter(int n) => {
  'uuid': 'chapter-$n',
  'index': n - 1,
  'ordered': n * 10,
  'name': '第 $n 话',
  'size': 12,
  'datetime_created': '2026-11-${n.toString().padLeft(2, '0')}',
  'prev': n > 1 ? 'chapter-${n - 1}' : null,
  'next': n < 24 ? 'chapter-${n + 1}' : null,
};

Map<String, dynamic> _fixture(String path) {
  Map<String, dynamic> page(List<Map<String, dynamic>> list) => {
    'list': list,
    'total': list.length,
    'limit': list.length,
    'offset': 0,
  };
  final comics = [for (var n = 1; n <= 24; n++) _comic(n)];
  final wrapped = page([
    for (final comic in comics) {'comic': comic},
  ]);
  const groups = {
    'default': {'path_word': 'default', 'count': 24, 'name': '默认'},
  };
  if (path.endsWith('/freeComic')) {
    return {
      'banners': [
        for (var n = 1; n <= 4; n++)
          {
            'cover': 'https://kira.invalid/cover/${n + 30}.png',
            'brief': '示例横幅 $n',
            'out_uuid': 'sample-$n',
            'type': 1,
            'comic': _comic(n),
          },
      ],
      'recs': wrapped,
    };
  }
  if (path.endsWith('/recs')) return wrapped;
  if (path.endsWith('/search/key')) {
    return page([
      for (var n = 1; n <= 10; n++) {'keyword': '示例关键词 $n'},
    ]);
  }
  if (path.endsWith('/theme/comic/count')) {
    return page([
      for (var n = 1; n <= 20; n++)
        {'name': '题材 $n', 'path_word': 'theme-$n', 'count': n * 12},
    ]);
  }
  if (path.endsWith('/query')) return {'collect': null, 'browse': null};
  if (path.contains('/comic2/')) {
    return {'comic': _comic(1), 'groups': groups, 'popular': 116900};
  }
  if (path.endsWith('/chapters')) {
    return page([for (var n = 1; n <= 24; n++) _chapter(n)]);
  }
  if (path.contains('/chapter/')) {
    final uuid = path.split('/').last;
    final number = int.tryParse(uuid.split('-').last) ?? 1;
    return {
      'chapter': {
        ..._chapter(number),
        'contents': [
          for (var n = 1; n <= 12; n++)
            {'url': 'https://kira.invalid/page/$n.png'},
        ],
      },
    };
  }
  if (path.endsWith('/comics') || path.endsWith('/search/comic')) {
    return page(comics);
  }
  return page(const []);
}

final _images = <String, Future<Uint8List>>{};

Future<Uint8List> _image(int number, {required bool page}) =>
    _images.putIfAbsent('$page$number', () => _drawImage(number, page: page));

/// 自绘几何图形：封面用色块，漫画页用分格与页码，便于看出裁切和跨折痕。
Future<Uint8List> _drawImage(int number, {required bool page}) async {
  final size = page ? const Size(900, 1300) : const Size(480, 640);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final hue = (number * 47) % 360.0;
  final bounds = Offset.zero & size;
  if (page) {
    canvas.drawRect(bounds, Paint()..color = Colors.white);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = Colors.black;
    final shade = Paint()
      ..color = HSLColor.fromAHSL(1, hue, .25, .82).toColor();
    for (final panel in const [
      Rect.fromLTRB(30, 30, 870, 430),
      Rect.fromLTRB(30, 460, 430, 860),
      Rect.fromLTRB(460, 460, 870, 860),
      Rect.fromLTRB(30, 890, 870, 1270),
    ]) {
      canvas.drawRect(panel, shade);
      canvas.drawCircle(panel.center, 90, Paint()..color = Colors.white70);
      canvas.drawRect(panel, line);
    }
  } else {
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, bounds.bottomRight, [
          HSLColor.fromAHSL(1, hue, .55, .6).toColor(),
          HSLColor.fromAHSL(1, (hue + 50) % 360, .55, .35).toColor(),
        ]),
    );
    canvas.drawCircle(
      const Offset(330, 180),
      90,
      Paint()..color = Colors.white30,
    );
  }
  final text = TextPainter(
    text: TextSpan(
      text: '$number',
      style: TextStyle(
        fontSize: page ? 160 : 200,
        fontWeight: FontWeight.bold,
        color: page ? Colors.black : Colors.white,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, bounds.center - text.size.center(Offset.zero));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

// ---------------------------------------------------------------- 桌面预览

typedef _Pose = ({EdgeInsets padding, DuoDisplay display});

const _poses = <String, _Pose>{
  'closed-portrait': (
    padding: EdgeInsets.only(right: 84, bottom: 34),
    display: DuoDisplay(
      viewSize: Size(466, 678),
      barEdge: DuoBarEdge.right,
      occlusions: [
        Rect.fromLTWH(382, 0, 84, 170),
        Rect.fromLTWH(399.7, 29.3, 37, 37),
      ],
    ),
  ),
  'closed-landscape': (
    padding: EdgeInsets.only(right: 84, bottom: 21),
    display: DuoDisplay(
      viewSize: Size(678, 466),
      barEdge: DuoBarEdge.right,
      occlusions: [Rect.fromLTWH(594, 384, 84, 82)],
    ),
  ),
  'book': (
    padding: EdgeInsets.only(right: 84, bottom: 21),
    display: DuoDisplay(
      viewSize: Size(951, 669),
      barEdge: DuoBarEdge.right,
      foldBounds: Rect.fromLTWH(455.5, 0, 40, 669),
      halfOpened: true,
      occlusions: [Rect.fromLTWH(867, 0, 84, 120)],
    ),
  ),
  'open-landscape': (
    padding: EdgeInsets.only(right: 84, bottom: 21),
    display: DuoDisplay(
      viewSize: Size(951, 669),
      barEdge: DuoBarEdge.right,
      foldBounds: Rect.fromLTWH(455.5, 0, 40, 669),
      occlusions: [Rect.fromLTWH(867, 0, 84, 120)],
    ),
  ),
  // 两个 App 分屏：控件各在外侧，折痕落在窗口内侧边缘。
  'split-left': (
    padding: EdgeInsets.only(bottom: 21),
    display: DuoDisplay(
      viewSize: Size(469, 669),
      barEdge: DuoBarEdge.left,
      foldBounds: Rect.fromLTWH(455.5, 0, 13.5, 669),
      halfOpened: true,
    ),
  ),
  'split-right': (
    padding: EdgeInsets.only(right: 84, bottom: 21),
    display: DuoDisplay(
      viewSize: Size(469, 669),
      barEdge: DuoBarEdge.right,
      foldBounds: Rect.fromLTWH(0, 0, 13.5, 669),
      halfOpened: true,
      occlusions: [Rect.fromLTWH(385, 0, 84, 120)],
    ),
  ),
  'open-portrait': (
    padding: EdgeInsets.only(top: 82, bottom: 34),
    display: DuoDisplay(
      viewSize: Size(669, 951),
      foldBounds: Rect.fromLTWH(0, 455.5, 669, 40),
      occlusions: [Rect.fromLTWH(535, 0, 134, 82)],
    ),
  ),
};

final _previewPose = ValueNotifier<_Pose>(_poses['closed-portrait']!);
final _previewKey = GlobalKey();

class _PreviewFrame extends StatelessWidget {
  const _PreviewFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _previewPose,
    child: child,
    builder: (context, pose, child) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => DuoDisplayService.instance.display.value = pose.display,
      );
      final size = pose.display.viewSize;
      return Directionality(
        textDirection: TextDirection.ltr,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: size.width,
          maxWidth: size.width,
          minHeight: size.height,
          maxHeight: size.height,
          child: RepaintBoundary(
            key: _previewKey,
            child: MediaQuery(
              data: MediaQueryData(
                size: size,
                devicePixelRatio: 2,
                padding: pose.padding,
                viewPadding: pose.padding,
              ),
              child: child!,
            ),
          ),
        ),
      );
    },
  );
}

Future<Uint8List> _previewShot() async {
  final boundary =
      _previewKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
