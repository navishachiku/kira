import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/app_radius.dart';
import '../../theme/app_spacing.dart';
import 'novel_reader_dialogue.dart';

/// 直排的一个排版单元：一个汉字、一个标点，或一整段横躺的西文。
enum _CellKind {
  /// 正立，占一字高；一两位数字并排成一格（纵中横）。
  upright,

  /// 顺时针旋转 90°：西文单词、括号、破折号与省略号。
  sideways,

  /// 只占位置的空白。
  space,

  /// 段内强制换列。
  lineBreak,
}

class _Cell {
  _Cell(this.start, this.end, this.kind, this.glyph, this.run, this.advance);

  final int start;
  final int end;
  final _CellKind kind;
  final String glyph;
  final _Run run;
  final double advance;
  double top = 0;
}

class _Run {
  _Run(this.end, this.style, this.recognizer)
    : underline = style.decoration?.contains(TextDecoration.underline) ?? false;

  final int end;
  final TextStyle style;
  final GestureRecognizer? recognizer;
  final bool underline;

  late final TextStyle _plain = style.copyWith(
    height: 1,
    letterSpacing: 0,
    wordSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
    decoration: TextDecoration.none,
  );

  /// 字体自带的直排字形负责把句号、逗号移到格子右上角。
  late final TextStyle _upright = _plain.copyWith(
    fontFeatures: const [FontFeature.enable('vert')],
  );

  TextPainter painter(String glyph, _CellKind kind) => _GlyphCache.instance
      .painter(glyph, kind == _CellKind.upright ? _upright : _plain);
}

/// 单字排版结果缓存：正文常用字高度重复，翻页时不必逐字重排。
class _GlyphCache {
  static final instance = _GlyphCache();
  static const _capacity = 4096;

  final _painters = <(String, TextStyle), TextPainter>{};

  TextPainter painter(String glyph, TextStyle style) {
    final cached = _painters[(glyph, style)];
    if (cached != null) return cached;
    if (_painters.length >= _capacity) clear();
    return _painters[(glyph, style)] = TextPainter(
      text: TextSpan(text: glyph, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void clear() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }
}

/// 不能出现在列首的字符（避头）。
const _noColumnStart =
    '，。、；：！？）］｝」』】》〉〕〗”’…—～·・ーゝゞ々'
    'ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ,.!?:;)]}';

/// 不能出现在列尾的字符（避尾）。
const _noColumnEnd = '（［｛「『【《〈〔〖“‘([{';

/// 直排时需要横躺的全角标点；弯引号按直排惯例换成直角引号。
const _sidewaysGlyphs = {
  '“': '『',
  '”': '』',
  '‘': '「',
  '’': '」',
  '（': '（',
  '）': '）',
  '［': '［',
  '］': '］',
  '｛': '｛',
  '｝': '｝',
  '「': '「',
  '」': '」',
  '『': '『',
  '』': '』',
  '【': '【',
  '】': '】',
  '〔': '〔',
  '〕': '〕',
  '〖': '〖',
  '〗': '〗',
  '《': '《',
  '》': '》',
  '〈': '〈',
  '〉': '〉',
  '—': '—',
  '–': '–',
  '―': '―',
  '─': '─',
  '…': '…',
  '‥': '‥',
  '～': '～',
  '〜': '〜',
  '－': '－',
  '＝': '＝',
  '｜': '｜',
  'ー': 'ー',
};

/// 半角标点单独出现时，这些需要横躺，其余正立。
const _sidewaysAscii = '()[]{}<>-~=|/\\:;_';

bool _isLatin(int code) =>
    code > 0x20 && code < 0x7F || code >= 0xA1 && code < 0x530;

bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

/// 不会与后续字符组合成字素簇的常用汉字、假名与全角标点。
bool _isSimple(int code) =>
    code >= 0x3000 && code < 0xA000 && code != 0x3099 && code != 0x309A ||
    code >= 0xFF00 && code < 0xFFF0;

bool _joins(int code) =>
    code >= 0xFE00 && code <= 0xFE0F ||
    code == 0x3099 ||
    code == 0x309A ||
    code == 0x200D ||
    code == 0xDB40;

/// 一段文字的直排结果：每列对应分页器眼中的一「行」。
///
/// 分列只取决于全文与列高；按片段渲染时传入同一段全文与片段区间，
/// 片段起点一定是列首，因此与分页测量得到的分列完全一致。
class NovelVerticalLayout {
  factory NovelVerticalLayout(
    TextSpan span, {
    required TextScaler textScaler,
    required double extent,
    int start = 0,
    int? end,
  }) {
    final base = span.style ?? const TextStyle();
    final size = textScaler.scale(base.fontSize ?? 14);
    final text = span.toPlainText(includeSemanticsLabels: false);
    final layout = NovelVerticalLayout._(
      em: size,
      pitch: size * (base.height ?? 1.5),
      length: text.length,
    );
    final cells = layout._cells(
      text,
      _runs(span, size),
      math.max(extent, size),
      size + (base.letterSpacing ?? 0),
    );
    final stop = end ?? text.length;
    layout._breakColumns(
      [
        for (final cell in cells)
          if (cell.start >= start && cell.end <= stop) cell,
      ],
      text,
      math.max(extent, size),
      continued: start > 0,
    );
    return layout;
  }

  NovelVerticalLayout._({
    required this.em,
    required this.pitch,
    required this.length,
  });

  final double em;

  /// 列距，等于横排时的行高。
  final double pitch;
  final int length;
  final _columns = <List<_Cell>>[];

  int get columnCount => _columns.length;
  double get width => pitch * _columns.length;

  /// 每列起始字符偏移，末项为文本长度，与横排的行边界同义。
  List<int> get columnOffsets => [
    0,
    for (final column in _columns.skip(1)) column.first.start,
    length,
  ];

  static List<_Run> _runs(TextSpan span, double size) {
    final runs = <_Run>[];
    var offset = 0;
    void visit(InlineSpan node, TextStyle inherited, GestureRecognizer? tap) {
      if (node is! TextSpan) return;
      final style = inherited.merge(node.style).copyWith(fontSize: size);
      final recognizer = node.recognizer ?? tap;
      final text = node.text;
      if (text != null && text.isNotEmpty) {
        runs.add(_Run(offset += text.length, style, recognizer));
      }
      for (final child in node.children ?? const <InlineSpan>[]) {
        visit(child, style, recognizer);
      }
    }

    visit(span, const TextStyle(), null);
    if (runs.isEmpty) runs.add(_Run(0, span.style ?? const TextStyle(), null));
    return runs;
  }

  List<_Cell> _cells(
    String text,
    List<_Run> runs,
    double extent,
    double advance,
  ) {
    final cells = <_Cell>[];
    var runIndex = 0;
    var index = 0;
    void add(int end, _CellKind kind, String glyph, [double? size]) {
      cells.add(
        _Cell(index, end, kind, glyph, runs[runIndex], size ?? advance),
      );
      index = end;
    }

    while (index < text.length) {
      while (runIndex + 1 < runs.length && index >= runs[runIndex].end) {
        runIndex++;
      }
      final code = text.codeUnitAt(index);
      if (code == 0x0A) {
        add(index + 1, _CellKind.lineBreak, '', 0);
      } else if (code == 0x20 || code == 0x09 || code == 0xA0) {
        add(index + 1, _CellKind.space, '', em * 0.3);
      } else if (code == 0x3000) {
        add(index + 1, _CellKind.space, '');
      } else if (_isLatin(code)) {
        var stop = index + 1;
        while (stop < text.length && _isLatin(text.codeUnitAt(stop))) {
          stop++;
        }
        // 单词内的弯撇号属于西文，不能换成直角引号。
        while (stop + 1 < text.length &&
            text[stop] == '’' &&
            _isLatin(text.codeUnitAt(stop + 1))) {
          stop++;
          while (stop < text.length && _isLatin(text.codeUnitAt(stop))) {
            stop++;
          }
        }
        final word = text.substring(index, stop);
        if (_standsUpright(word)) {
          add(stop, _CellKind.upright, word);
        } else {
          _addWord(word, runs[runIndex], extent, (part, width) {
            add(index + part.length, _CellKind.sideways, part, width);
          });
        }
      } else {
        var stop = index + 1;
        final next = stop < text.length ? text.codeUnitAt(stop) : 0;
        if (!_isSimple(code) || _joins(next)) {
          stop = index + text.substring(index).characters.first.length;
        }
        final glyph = text.substring(index, stop);
        final sideways = _sidewaysGlyphs[glyph];
        add(
          stop,
          sideways == null ? _CellKind.upright : _CellKind.sideways,
          sideways ?? glyph,
        );
      }
    }
    return cells;
  }

  /// 单个字母、一两位数字与短促的叹问号正立，其余西文横躺。
  static bool _standsUpright(String word) {
    if (word.length == 1) return !_sidewaysAscii.contains(word);
    if (word.length > 2) return false;
    return word.codeUnits.every(_isDigit) ||
        word.codeUnits.every((code) => code == 0x21 || code == 0x3F);
  }

  /// 比整列还长的西文（网址等）按字符切开，避免冲出页面。
  static void _addWord(
    String word,
    _Run run,
    double extent,
    void Function(String part, double width) add,
  ) {
    var rest = word;
    while (rest.isNotEmpty) {
      var part = rest;
      var width = run.painter(part, _CellKind.sideways).width;
      while (width > extent && part.length > 1) {
        final fit = (part.length * extent / width).floor();
        part = part.substring(0, fit.clamp(1, part.length - 1));
        width = run.painter(part, _CellKind.sideways).width;
      }
      add(part, width);
      rest = rest.substring(part.length);
    }
  }

  void _breakColumns(
    List<_Cell> cells,
    String text,
    double extent, {
    required bool continued,
  }) {
    var first = 0;
    while (first < cells.length) {
      var used = 0.0;
      var next = first;
      while (next < cells.length) {
        final cell = cells[next];
        // 单词间空格落在列首时不占高度。
        final advance =
            next == first &&
                cell.kind == _CellKind.space &&
                cell.advance < em &&
                (first > 0 || continued)
            ? 0.0
            : cell.advance;
        if (next > first && used + advance > extent + 0.001) break;
        cell.top = used;
        used += advance;
        next++;
        if (cell.kind == _CellKind.lineBreak) break;
      }
      if (next < cells.length && cells[next - 1].kind != _CellKind.lineBreak) {
        next = _avoidForbiddenBreak(cells, first, next, text);
      }
      _columns.add(cells.sublist(first, next));
      first = next;
    }
    if (_columns.isEmpty) _columns.add(const []);
  }

  /// 避头避尾：把断点前移，最多带走三格；仍不合规则就按原处断开。
  static int _avoidForbiddenBreak(
    List<_Cell> cells,
    int first,
    int at,
    String text,
  ) {
    for (var index = at; index > first + 1 && index > at - 4; index--) {
      if (!_noColumnStart.contains(text[cells[index].start]) &&
          !_noColumnEnd.contains(text[cells[index - 1].start])) {
        return index;
      }
    }
    return at;
  }
}

/// 直排正文：列由右向左，字由上向下。高度必须有界，宽度等于列数乘列距。
class NovelVerticalText extends LeafRenderObjectWidget {
  const NovelVerticalText({
    super.key,
    required this.span,
    this.textScaler,
    this.start = 0,
    this.end,
    this.dialogue,
    this.presentation,
  });

  /// 段落全文；只显示 [start] 到 [end] 的部分。
  final TextSpan span;
  final TextScaler? textScaler;
  final int start;
  final int? end;
  final NovelDialogueParagraph? dialogue;
  final NovelDialoguePresentation? presentation;

  @override
  RenderNovelVerticalText createRenderObject(BuildContext context) =>
      RenderNovelVerticalText().._update(this, context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderNovelVerticalText renderObject,
  ) => renderObject._update(this, context);
}

class RenderNovelVerticalText extends RenderBox
    with RelayoutWhenSystemFontsChangeMixin {
  TextSpan _span = const TextSpan();
  TextScaler _scaler = TextScaler.noScaling;
  int _start = 0;
  int? _end;
  NovelDialogueParagraph? _dialogue;
  Color? _fill;
  late NovelVerticalLayout _layout;
  double? _layoutExtent;

  void _update(NovelVerticalText widget, BuildContext context) {
    final scaler = widget.textScaler ?? MediaQuery.textScalerOf(context);
    final change = _span.compareTo(widget.span);
    if (change == RenderComparison.layout ||
        _scaler != scaler ||
        _start != widget.start ||
        _end != widget.end) {
      _layoutExtent = null;
      markNeedsLayout();
      markNeedsSemanticsUpdate();
    } else if (!identical(_span, widget.span)) {
      // 仅颜色或链接回调变化：列不变，字格重新取样式。
      _layoutExtent = null;
      markNeedsLayout();
    }
    final fill = widget.presentation?.background;
    if (_fill != fill || !identical(_dialogue, widget.dialogue)) {
      markNeedsPaint();
    }
    _span = widget.span;
    _scaler = scaler;
    _start = widget.start;
    _end = widget.end;
    _dialogue = widget.dialogue;
    _fill = fill;
  }

  @override
  void systemFontsDidChange() {
    _GlyphCache.instance.clear();
    _layoutExtent = null;
    super.systemFontsDidChange();
  }

  NovelVerticalLayout _layoutFor(double extent) => NovelVerticalLayout(
    _span,
    textScaler: _scaler,
    extent: extent,
    start: _start,
    end: _end,
  );

  @override
  double computeMinIntrinsicWidth(double height) =>
      height.isFinite ? _layoutFor(height).width : 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      computeMinIntrinsicWidth(height);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(_layoutFor(constraints.maxHeight).width, constraints.maxHeight),
  );

  @override
  void performLayout() {
    assert(constraints.hasBoundedHeight, '直排正文需要有界高度');
    final extent = constraints.maxHeight;
    if (_layoutExtent != extent) {
      _layout = _layoutFor(extent);
      _layoutExtent = extent;
    }
    size = constraints.constrain(Size(_layout.width, extent));
  }

  /// 横向可见区间（自身坐标）覆盖的原文区间；没有完整露出任何列时为 null。
  (int, int)? visibleRange(double left, double right) {
    int? start;
    int? end;
    for (var index = 0; index < _layout._columns.length; index++) {
      final column = _layout._columns[index];
      final center = _center(index);
      if (column.isEmpty ||
          center + _layout.em / 2 <= left ||
          center - _layout.em / 2 >= right) {
        continue;
      }
      start ??= column.first.start;
      end = column.last.end;
    }
    return start == null || end == null ? null : (start, end);
  }

  double _center(int column) => size.width - (column + 0.5) * _layout.pitch;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is! PointerDownEvent) return;
    final position = entry.localPosition;
    final column = ((size.width - position.dx) / _layout.pitch).floor();
    if (column < 0 || column >= _layout._columns.length) return;
    for (final cell in _layout._columns[column]) {
      if (position.dy >= cell.top && position.dy < cell.top + cell.advance) {
        cell.run.recognizer?.addPointer(event);
        return;
      }
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final text = _span.toPlainText();
    config
      ..isSemanticBoundary = true
      ..label = text.substring(
        _start.clamp(0, text.length),
        (_end ?? text.length).clamp(_start, text.length),
      )
      ..textDirection = TextDirection.ltr;
  }

  @override
  Rect get paintBounds => super.paintBounds.inflate(AppSpacing.xs);

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    _paintDialogue(canvas);
    for (var index = 0; index < _layout._columns.length; index++) {
      final center = _center(index);
      for (final cell in _layout._columns[index]) {
        _paintCell(canvas, cell, center);
      }
    }
    canvas.restore();
  }

  void _paintCell(Canvas canvas, _Cell cell, double center) {
    if (cell.kind == _CellKind.upright || cell.kind == _CellKind.sideways) {
      final painter = cell.run.painter(cell.glyph, cell.kind);
      final middle = Offset(center, cell.top + cell.advance / 2);
      final corner = Offset(-painter.width / 2, -painter.height / 2);
      if (cell.kind == _CellKind.upright) {
        painter.paint(canvas, middle + corner);
      } else {
        canvas
          ..save()
          ..translate(middle.dx, middle.dy)
          ..rotate(math.pi / 2);
        painter.paint(canvas, corner);
        canvas.restore();
      }
    }
    if (cell.run.underline && cell.advance > 0) {
      // 直排的下划线画在字的右侧。
      final x = center + _layout.em * 0.6;
      canvas.drawLine(
        Offset(x, cell.top),
        Offset(x, cell.top + cell.advance),
        Paint()
          ..color = cell.run.style.color ?? const Color(0xFF000000)
          ..strokeWidth = 1,
      );
    }
  }

  /// 对白底色：逐列合并相邻字格，与旁白相接的一端内收，不压到旁白。
  void _paintDialogue(Canvas canvas) {
    final fill = _fill;
    final ranges = _dialogue?.ranges;
    if (fill == null || fill.a == 0 || ranges == null || ranges.isEmpty) {
      return;
    }
    final paint = Paint()..color = fill;
    final padding = (_layout.em * 0.12).clamp(AppSpacing.xs / 2, AppSpacing.xs);
    for (var index = 0; index < _layout._columns.length; index++) {
      final column = _layout._columns[index];
      if (column.isEmpty) continue;
      final center = _center(index);
      for (final range in ranges) {
        if (range.end <= column.first.start) continue;
        if (range.start >= column.last.end) break;
        final inside = [
          for (final cell in column)
            if (cell.start >= range.start && cell.end <= range.end) cell,
        ];
        if (inside.isEmpty) continue;
        final top = identical(inside.first, column.first) ? -padding : 1.0;
        final bottom = identical(inside.last, column.last) ? padding : -1.0;
        canvas.drawRRect(
          RRect.fromLTRBR(
            center - _layout.em / 2 - padding,
            inside.first.top + top,
            center + _layout.em / 2 + padding,
            inside.last.top + inside.last.advance + bottom,
            const Radius.circular(AppRadius.xs),
          ),
          paint,
        );
      }
    }
  }
}
