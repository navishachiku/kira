import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 由父层驱动的仿真书页翻页，仅负责渲染，不处理手势或提交页码。
///
/// [animation] 的 0/1 分别表示起始/完成。向前翻时当前页从右侧卷起，
/// 向后翻时使用反向卷曲进度，让上一页从左侧展开。视口宽高必须有界。
/// [originY] 是落点相对视口高度的 0..1 坐标，决定卷起上角、下角或侧边。
/// [edge] 是向前翻时卷起的那一侧：左到右为右侧，右到左为左侧，上到下为底边。
/// 正文保持原排版；[turningPageBack] 必须使用独立的 widget 实例。
class NovelPageCurl extends StatelessWidget {
  const NovelPageCurl({
    super.key,
    required this.animation,
    required this.forward,
    required this.originY,
    required this.paperColor,
    required this.turningPage,
    required this.turningPageBack,
    required this.underneath,
    this.edge = AxisDirection.right,
  });

  final AxisDirection edge;
  final Animation<double> animation;
  final bool forward;
  final double originY;
  final Color paperColor;
  final Widget turningPage;
  final Widget turningPageBack;
  final Widget underneath;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          assert(
            constraints.hasBoundedWidth && constraints.hasBoundedHeight,
            'NovelPageCurl requires a bounded viewport.',
          );
          final size = constraints.biggest;
          final dark = paperColor.computeLuminance() < 0.25;
          final backColor = Color.lerp(
            paperColor,
            dark ? Colors.white : Colors.black,
            dark ? 0.045 : 0.025,
          )!;
          // 子树固定在帧 builder 外，动画只改变裁剪与绘制，不重排正文。
          final front = RepaintBoundary(
            child: ColoredBox(color: paperColor, child: turningPage),
          );
          final back = Opacity(
            opacity: 0.16,
            child: RepaintBoundary(child: turningPageBack),
          );
          final below = RepaintBoundary(
            child: ColoredBox(color: paperColor, child: underneath),
          );

          return AnimatedBuilder(
            animation: animation,
            child: below,
            builder: (context, underneathLayer) {
              final value = animation.value.clamp(0.0, 1.0);
              final curl = forward ? value : 1.0 - value;
              final geometry = _CurlGeometry(size, curl, originY, edge: edge);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    excluding: curl == 0,
                    child: underneathLayer!,
                  ),
                  ExcludeSemantics(
                    excluding: curl == 1,
                    child: ClipPath(
                      clipper: _CurlClipper(geometry.frontPath),
                      clipBehavior: curl == 0 ? Clip.hardEdge : Clip.antiAlias,
                      child: front,
                    ),
                  ),
                  CustomPaint(painter: _CurlShadowPainter(geometry)),
                  IgnorePointer(
                    child: ExcludeSemantics(
                      child: ClipPath(
                        clipper: _CurlClipper(geometry.backPath),
                        child: ColoredBox(
                          color: backColor,
                          child: Transform(
                            transform: geometry.reflection,
                            transformHitTests: false,
                            child: back,
                          ),
                        ),
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _CurlSurfacePainter(
                      geometry,
                      paperColor,
                      backColor,
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// 给 [PageView] 的一页套上仿真翻页：手势、惯性与换页仍由 PageView 负责，
/// 本组件只抵消平移并绘制卷页，因此可与缩放、接话等既有行为共存。
///
/// 相邻两页中，前一页绘制卷起的纸张，后一页只画纸张以外的区域——
/// PageView 总把后一页画在上层，不能依赖叠放次序盖住它。
class PageCurlItem extends StatelessWidget {
  const PageCurlItem({
    super.key,
    required this.controller,
    required this.index,
    required this.itemCount,
    required this.edge,
    required this.originY,
    required this.backColor,
    required this.backBuilder,
    required this.child,
    this.spread = false,
  });

  final PageController controller;
  final int index;
  final int itemCount;
  final AxisDirection edge;
  final ValueGetter<double> originY;
  final Color backColor;

  /// 纸背内容，仅在翻动期间构建。单页传本页（会镜像显示）；
  /// 双页传下一个跨页，翻过去的半页正好落成它的前半边。
  final WidgetBuilder backBuilder;
  final bool spread;
  final Widget child;

  /// 静止、首尾越界与隔页跳转途中的非相邻页都按原样显示。
  double _turnOffset() {
    if (!controller.hasClients) return 0;
    final position = controller.position;
    if (!position.hasPixels || !position.hasContentDimensions) return 0;
    final offset = (controller.page ?? index.toDouble()) - index;
    // 距静止不足 0.1 像素才算停下，避免收尾跳位。
    if (offset.abs() * position.viewportDimension < 0.1 || offset.abs() >= 1) {
      return 0;
    }
    if (offset > 0 ? index + 1 >= itemCount : index == 0) return 0;
    return offset;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final unit = switch (edge) {
          AxisDirection.left => Offset(-size.width, 0),
          AxisDirection.down => Offset(0, size.height),
          _ => Offset(size.width, 0),
        };
        return AnimatedBuilder(
          animation: controller,
          child: RepaintBoundary(child: child),
          builder: (context, page) {
            final offset = _turnOffset();
            final turning = offset > 0;
            final geometry = offset == 0
                ? null
                : _CurlGeometry(
                    size,
                    turning ? offset : offset + 1,
                    originY(),
                    edge: edge,
                    spread: spread,
                  );
            // 前一页裁成纸张正面；后一页依次让出正面与纸背。
            final outer = turning
                ? geometry?.frontPath
                : geometry?.outside(geometry.frontPath, size);
            final inner = turning
                ? null
                : geometry?.outside(geometry.backPath, size);
            return Transform.translate(
              offset: unit * offset,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _clip(outer, _clip(inner, page!)),
                  if (geometry != null)
                    IgnorePointer(
                      child: _clip(
                        turning ? null : outer,
                        _clip(
                          inner,
                          CustomPaint(painter: _CurlShadowPainter(geometry)),
                        ),
                      ),
                    ),
                  if (geometry != null && turning) ...[
                    IgnorePointer(
                      child: ExcludeSemantics(
                        child: ClipPath(
                          clipper: _CurlClipper(geometry.backPath),
                          child: ColoredBox(
                            color: backColor,
                            child: Transform(
                              transform: spread
                                  ? geometry.reflection * _mirror(size)
                                  : geometry.reflection,
                              child: _PageCurlBack(
                                key: ValueKey(index),
                                builder: backBuilder,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _CurlSurfacePainter(geometry, null, backColor),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 不裁剪时也保留 [ClipPath]，翻动前后不重建页面子树。
  static Widget _clip(Path? path, Widget child) => ClipPath(
    clipper: path == null ? null : _CurlClipper(path),
    clipBehavior: path == null ? Clip.none : Clip.antiAlias,
    child: child,
  );

  /// 双页纸背要正向可读：先沿中缝镜像，再随纸张反射回来。
  static Matrix4 _mirror(Size size) => Matrix4.identity()
    ..setEntry(0, 0, -1)
    ..setEntry(0, 3, size.width);
}

/// 纸背只构建一次，翻动的每一帧不重建图片子树。
class _PageCurlBack extends StatefulWidget {
  const _PageCurlBack({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  State<_PageCurlBack> createState() => _PageCurlBackState();
}

class _PageCurlBackState extends State<_PageCurlBack> {
  late final Widget _child = RepaintBoundary(child: widget.builder(context));

  @override
  Widget build(BuildContext context) => _child;
}

/// 纸角沿连续轨迹移动，折线是原纸角与移动纸角的垂直平分线。
/// 折线附近按半圆柱投影，远离卷边的纸背仅反射，不整体缩放纸张。
class _CurlGeometry {
  /// 先按「从右侧卷起」求解，再整体映射到 [edge]；[spread] 为 true 时
  /// 只有靠 [edge] 的半边是活页，绕中缝翻到另一半，另一半保持不动。
  _CurlGeometry(
    Size viewport,
    double curl,
    double originY, {
    AxisDirection edge = AxisDirection.right,
    bool spread = false,
  }) {
    final flipped = axisDirectionToAxis(edge) == Axis.vertical
        ? viewport.flipped
        : viewport;
    final spine = spread ? flipped.width / 2 : 0.0;
    final size = Size(flipped.width - spine, flipped.height);
    final rect = Offset.zero & size;
    if (size.isEmpty || curl == 0 || curl == 1) {
      frontPath = curl == 0
          ? (Path()..addRect(Offset.zero & viewport))
          : Path();
      return;
    }

    strength = math.sin(math.pi * curl);
    final origin = originY.clamp(0.0, 1.0);
    final fromBottom = origin >= 0.5;
    final corner = fromBottom ? rect.bottomRight : rect.topRight;
    final lift =
        math.min(size.height * 0.16, size.width * 0.2) *
        (origin - 0.5).abs() *
        2 *
        strength *
        // 双页的活页会落在另一半上：落下前先摆正，否则最后一刻纸角才归位，
        // 露出一块三角形再合上。
        (spread
            ? 1 - Curves.easeInOut.transform(((curl - 0.5) / 0.35).clamp(0, 1))
            : 1);
    final touch =
        corner - Offset(size.width * 2 * curl, fromBottom ? lift : -lift);
    final displacement = corner - touch;
    normal = displacement / displacement.distance;
    radius = math.min(
      size.shortestSide * 0.075 * strength,
      displacement.distance * 0.16,
    );
    final halfArc = math.pi * radius / 2;
    final bisector = (_project(corner) + _project(touch)) / 2;
    crease = bisector - halfArc;

    // 纯反射保留折线方向上的长度，原纸角恰好落在移动纸角上。
    // 不能对整个矩阵乘缩放系数，否则折线上的点也会滑动、纸面会缩水。
    reflection = Matrix4.identity()
      ..setEntry(0, 0, 1 - 2 * normal.dx * normal.dx)
      ..setEntry(0, 1, -2 * normal.dx * normal.dy)
      ..setEntry(1, 0, -2 * normal.dx * normal.dy)
      ..setEntry(1, 1, 1 - 2 * normal.dy * normal.dy)
      ..setEntry(0, 3, 2 * bisector * normal.dx)
      ..setEntry(1, 3, 2 * bisector * normal.dy);

    final corners = [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ];
    final front = _cut(corners, bisector, keepBelow: true);
    final back = _cut(corners, bisector, keepBelow: false);
    frontPath = _outline(front);
    backPath = _outline(back);
    frontRoll = _outline(_cut(front, crease, keepBelow: false));
    backRoll = _outline(_cut(back, crease + math.pi * radius, keepBelow: true));
    final ridge = front
        .where((point) => (_project(point) - bisector).abs() < 0.00001)
        .map(_bend)
        .toList();
    if (ridge.length >= 2) {
      ridgePath
        ..moveTo(ridge.first.dx, ridge.first.dy)
        ..lineTo(ridge.last.dx, ridge.last.dy);
    }
    gradientStart = normal * crease;
    gradientEnd = gradientStart + normal * radius;
    _place(edge, viewport, spine);
  }

  void _place(AxisDirection edge, Size viewport, double spine) {
    if (edge == AxisDirection.right && spine == 0) return;
    final transform = switch (edge) {
      AxisDirection.right => Matrix4.identity(),
      AxisDirection.left =>
        Matrix4.identity()
          ..setEntry(0, 0, -1)
          ..setEntry(0, 3, viewport.width),
      AxisDirection.down =>
        Matrix4.identity()
          ..setEntry(0, 0, 0)
          ..setEntry(0, 1, 1)
          ..setEntry(1, 0, 1)
          ..setEntry(1, 1, 0),
      AxisDirection.up => throw UnsupportedError('Upward pages are not used.'),
    }..translateByDouble(spine, 0, 0, 1);
    Path move(Path path) => path.transform(transform.storage);
    Offset point(Offset value) => MatrixUtils.transformPoint(transform, value);
    frontPath = move(frontPath);
    if (spine > 0) {
      frontPath.addPath(
        move(Path()..addRect(Rect.fromLTWH(-spine, 0, spine, viewport.height))),
        Offset.zero,
      );
    }
    backPath = move(backPath);
    frontRoll = move(frontRoll);
    backRoll = move(backRoll);
    ridgePath = move(ridgePath);
    normal = point(normal) - point(Offset.zero);
    gradientStart = point(gradientStart);
    gradientEnd = point(gradientEnd);
    reflection = transform * reflection * Matrix4.inverted(transform);
  }

  Path frontPath = Path();
  Path backPath = Path();
  Path frontRoll = Path();
  Path backRoll = Path();
  Path ridgePath = Path();
  Matrix4 reflection = Matrix4.identity();
  Offset normal = const Offset(1, 0);
  double crease = 0;
  double radius = 0;
  double strength = 0;
  Offset gradientStart = Offset.zero;
  Offset gradientEnd = Offset.zero;

  /// [path] 以外的区域。用奇偶填充而不是 `Path.combine`：翻页首尾纸张只剩
  /// 极窄一条时，路径布尔运算会抛错或得到空区域，画面会闪一帧。
  Path outside(Path path, Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect((Offset.zero & size).expandToInclude(path.getBounds()).inflate(1))
    ..addPath(path, Offset.zero);

  bool get active => radius > 0 && !backPath.getBounds().isEmpty;

  double _project(Offset point) => point.dx * normal.dx + point.dy * normal.dy;

  Offset _bend(Offset point) {
    final distance = _project(point) - crease;
    if (distance <= 0) return point;
    final arc = math.pi * radius;
    final projected = distance < arc
        ? radius * math.sin(distance / radius)
        : arc - distance;
    return point + normal * (projected - distance);
  }

  List<Offset> _cut(
    List<Offset> polygon,
    double limit, {
    required bool keepBelow,
  }) {
    if (polygon.isEmpty) return [];
    final result = <Offset>[];
    var previous = polygon.last;
    var previousDistance = _project(previous) - limit;
    for (final point in polygon) {
      final distance = _project(point) - limit;
      final inside = keepBelow ? distance <= 0 : distance >= 0;
      final previousInside = keepBelow
          ? previousDistance <= 0
          : previousDistance >= 0;
      if (inside != previousInside) {
        result.add(
          previous +
              (point - previous) *
                  (previousDistance / (previousDistance - distance)),
        );
      }
      if (inside) result.add(point);
      previous = point;
      previousDistance = distance;
    }
    return result;
  }

  Path _outline(List<Offset> polygon) {
    if (polygon.length < 3) return Path();
    final first = _bend(polygon.first);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var index = 0; index < polygon.length; index++) {
      final start = polygon[index];
      final end = polygon[(index + 1) % polygon.length];
      final startProjection = _project(start);
      final span = _project(end) - startProjection;
      // 在圆柱与平面的交界处分段，避免长边插值切掉卷边或制造折角。
      final stops = <double>[0, 1];
      if (span.abs() > 0.00001) {
        for (final limit in [crease, crease + math.pi * radius]) {
          final fraction = (limit - startProjection) / span;
          if (fraction > 0 && fraction < 1) stops.add(fraction);
        }
      }
      stops.sort();
      for (var segment = 1; segment < stops.length; segment++) {
        final from = stops[segment - 1];
        final to = stops[segment];
        final middle = startProjection + span * (from + to) / 2 - crease;
        final steps = middle > 0 && middle < math.pi * radius ? 16 : 1;
        for (var step = 1; step <= steps; step++) {
          final fraction = from + (to - from) * step / steps;
          final point = _bend(start + (end - start) * fraction);
          path.lineTo(point.dx, point.dy);
        }
      }
    }
    return path..close();
  }
}

class _CurlClipper extends CustomClipper<Path> {
  const _CurlClipper(this.path);

  final Path path;

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(_CurlClipper oldClipper) => oldClipper.path != path;
}

class _CurlShadowPainter extends CustomPainter {
  const _CurlShadowPainter(this.geometry);

  final _CurlGeometry geometry;

  @override
  void paint(Canvas canvas, Size size) {
    if (!geometry.active) return;
    final radius = geometry.radius;
    canvas.drawPath(
      geometry.backPath.shift(geometry.normal * (radius * 0.28)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18 * geometry.strength)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.38),
    );
    canvas.drawPath(
      geometry.ridgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.32
        ..color = Colors.black.withValues(alpha: 0.12 * geometry.strength)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.2),
    );
  }

  @override
  bool shouldRepaint(_CurlShadowPainter oldDelegate) =>
      oldDelegate.geometry != geometry;
}

class _CurlSurfacePainter extends CustomPainter {
  const _CurlSurfacePainter(this.geometry, this.paperColor, this.backColor);

  final _CurlGeometry geometry;

  /// 为 null 时以半透明明暗叠在画面上（漫画），否则用纸色盖住卷边文字。
  final Color? paperColor;
  final Color backColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (!geometry.active) return;
    final paperColor = this.paperColor;
    if (paperColor == null) return _paintTranslucent(canvas);
    final dark = paperColor.computeLuminance() < 0.25;
    final start = geometry.gradientStart;
    final end = geometry.gradientEnd;
    final strength = geometry.strength;
    final frontLight = Color.lerp(
      paperColor,
      Colors.white,
      (dark ? 0.025 : 0.1) * strength,
    )!;
    final edge = Color.lerp(backColor, Colors.black, 0.2 * strength)!;
    // 圆柱上的正文投影会急剧变窄，卷边用纸色与连续明暗覆盖，平面正文
    // 保持清晰。渐变沿真实法线绘制，不能使用外接矩形的对角线方向。
    canvas.drawPath(
      geometry.frontRoll,
      Paint()
        ..shader = ui.Gradient.linear(
          start,
          end,
          [paperColor, frontLight, edge],
          [0, 0.42, 1],
        ),
    );
    // 纸背在纸面正面上方，最后绘制，避免卷边光影穿透到纸背之外。
    canvas.save();
    canvas.clipPath(geometry.backPath);
    canvas.drawPath(
      geometry.backRoll,
      Paint()
        ..shader = ui.Gradient.linear(
          start,
          end,
          [
            backColor,
            Color.lerp(
              backColor,
              Colors.white,
              (dark ? 0.04 : 0.16) * strength,
            )!,
            edge,
          ],
          [0, 0.65, 1],
        ),
    );
    canvas.restore();
    canvas.drawPath(
      geometry.ridgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = Colors.white.withValues(
          alpha: (dark ? 0.08 : 0.3) * strength,
        ),
    );
  }

  void _paintTranslucent(Canvas canvas) {
    final strength = geometry.strength;
    Paint shade(double light, double dark) =>
        Paint()
          ..shader = ui.Gradient.linear(
            geometry.gradientStart,
            geometry.gradientEnd,
            [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: light * strength),
              Colors.black.withValues(alpha: dark * strength),
            ],
            [0, 0.5, 1],
          );
    canvas.drawPath(geometry.frontRoll, shade(0.2, 0.4));
    canvas.save();
    canvas.clipPath(geometry.backPath);
    canvas.drawPath(geometry.backRoll, shade(0.24, 0.3));
    canvas.restore();
    canvas.drawPath(
      geometry.ridgePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = Colors.white.withValues(alpha: 0.3 * strength),
    );
  }

  @override
  bool shouldRepaint(_CurlSurfacePainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.paperColor != paperColor ||
      oldDelegate.backColor != backColor;
}
