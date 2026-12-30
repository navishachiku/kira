import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/novel.dart';
import '../models/novel_reader_rich.dart';
import 'chinese_converter.dart';

/// 小说「简体转繁体」的运行时状态。
///
/// 开关本身存放在小说阅读设置里，这里只同步当前值供阅读页以外的列表与
/// 详情页使用。转换只影响显示：进度、书签、搜索与下载始终保存原文。
class NovelTraditional extends ChangeNotifier {
  NovelTraditional._();

  static final instance = NovelTraditional._();

  bool _enabled = false;
  bool get enabled => _enabled;

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    notifyListeners();
    if (value && ChineseConverter.instance == null) {
      // 词库就绪前先显示原文，加载完成后再刷新一次。
      unawaited(ChineseConverter.warmUp().then((_) => notifyListeners()));
    }
  }

  /// 书名、卷名、章名等短文本。
  String text(String raw) =>
      _enabled ? ChineseConverter.instance?.convert(raw) ?? raw : raw;

  /// 转换整卷正文；段落数、段落长度与样式区间都不变。
  static Future<List<NovelReaderEntry>> convertEntries(
    List<NovelReaderEntry> entries,
  ) async {
    final converter = await ChineseConverter.load();
    final clock = Stopwatch()..start();
    // 与对白解析一致：每约 4ms 让出一次，避免长卷卡住界面。
    Future<void> breathe() async {
      if (clock.elapsedMicroseconds < 4000) return;
      await Future<void>.delayed(Duration.zero);
      clock.reset();
    }

    final result = <NovelReaderEntry>[];
    for (final entry in entries) {
      await breathe();
      // 繁体原著或繁体章节保持作者用字；逐章判断，兼容简繁混合的合集。
      final keep = entry.isImage || converter.isTraditional(entry.paragraphs);
      final paragraphs = <String>[];
      if (!keep) {
        for (final paragraph in entry.paragraphs) {
          paragraphs.add(converter.apply(paragraph));
          await breathe();
        }
      }
      final source = entry.entry;
      result.add(
        NovelReaderEntry(
          entryIndex: entry.entryIndex,
          entry: NovelContentEntry(
            name: converter.convert(source.name),
            contentType: source.contentType,
            content: source.content,
            startLines: source.startLines,
            endLines: source.endLines,
          ),
          paragraphs: keep ? entry.paragraphs : paragraphs,
          richParagraphs: keep
              ? entry.richParagraphs
              : {
                  for (final MapEntry(:key, :value)
                      in entry.richParagraphs.entries)
                    key: value.imageAlt.isEmpty
                        ? value
                        : NovelReaderRichParagraph(
                            runs: value.runs,
                            imagePath: value.imagePath,
                            imageAlt: converter.convert(value.imageAlt),
                            imageAspectRatio: value.imageAspectRatio,
                            heading: value.heading,
                          ),
                },
          showTitle: entry.showTitle,
        ),
      );
    }
    return result;
  }

  static final _htmlMarkup = RegExp(
    r'<(style|script)\b[^>]*>.*?</\1\s*>|<[^>]*>',
    caseSensitive: false,
    dotAll: true,
  );

  /// EPUB 原书排版：只转换标签之间的文字，不碰标签、样式与脚本。
  static Future<String> convertHtml(String html) async {
    final converter = await ChineseConverter.load();
    final texts = <String>[];
    html.splitMapJoin(
      _htmlMarkup,
      onMatch: (_) => '',
      onNonMatch: (text) {
        texts.add(text);
        return '';
      },
    );
    if (converter.isTraditional(texts)) return html;
    return html.splitMapJoin(_htmlMarkup, onNonMatch: converter.apply);
  }
}

/// 让依赖 [NovelTextContext.novelText] 的界面在开关变化后自动刷新。
class NovelTextScope extends InheritedNotifier<NovelTraditional> {
  NovelTextScope({super.key, required super.child})
    : super(notifier: NovelTraditional.instance);

  static void watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NovelTextScope>();
}

extension NovelTextContext on BuildContext {
  /// 小说名称、简介等只用于显示的文本；只能在 build 期间调用。
  String novelText(String raw) {
    NovelTextScope.watch(this);
    return NovelTraditional.instance.text(raw);
  }
}
