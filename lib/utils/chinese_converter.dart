import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_logger.dart';

/// 离线简体→繁体（台湾字形）转换，词库来自 OpenCC（见 `assets/opencc/`）。
///
/// 每个映射的 UTF-16 长度都不变，段落内偏移（进度、书签、朗读、对白区间）
/// 在转换前后指向同一位置。
class ChineseConverter {
  ChineseConverter._(
    this._chars,
    this._phrases,
    this._prefixes,
    this._simplified,
    this._traditional,
  );

  factory ChineseConverter.parse(String dictionary) {
    final chars = <int, int>{};
    final phrases = <String, String>{};
    final prefixes = <int, int>{};
    final simplified = <int>{};
    final traditional = <int>{};
    for (final line in dictionary.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split('\t');
      if (parts.length == 3) {
        final keys = parts[1].codeUnits;
        final values = parts[2].codeUnits;
        for (var i = 0; i < keys.length; i++) {
          chars[keys[i]] = values[i];
          if (parts[0] == 'S') simplified.add(keys[i]);
          traditional.add(values[i]);
        }
        continue;
      }
      final key = parts[0];
      // 与逐字转换结果相同的词省略译文，但仍参与最长匹配的切分。
      phrases[key] = parts.length == 2 ? parts[1] : '';
      final prefix = key.codeUnitAt(0) << 16 | key.codeUnitAt(1);
      prefixes[prefix] = math.max(prefixes[prefix] ?? 0, key.length);
    }
    traditional.removeAll(chars.keys);
    return ChineseConverter._(
      chars,
      phrases,
      prefixes,
      simplified,
      traditional,
    );
  }

  static const _asset = 'assets/opencc/s2tw.txt';
  static ChineseConverter? _instance;
  static Future<ChineseConverter>? _loading;

  /// 尚未加载时为 null；界面可先显示原文，不阻塞首帧。
  static ChineseConverter? get instance => _instance;

  @visibleForTesting
  static set instance(ChineseConverter? value) {
    _instance = value;
    _loading = null;
  }

  static Future<ChineseConverter> load() {
    if (_instance case final ready?) return Future.value(ready);
    return _loading ??= _load();
  }

  static Future<ChineseConverter> _load() async {
    try {
      final data = await rootBundle.load(_asset);
      final bytes = Uint8List.sublistView(data);
      final converter = await Isolate.run(
        () => ChineseConverter.parse(utf8.decode(bytes)),
      );
      _instance = converter;
      return converter;
    } catch (_) {
      // 失败不缓存，下次可重试。
      _loading = null;
      rethrow;
    }
  }

  /// 后台加载；失败只记录，界面继续显示原文。
  static Future<void> warmUp() async {
    try {
      await load();
    } catch (error, stack) {
      unawaited(
        AppLogger.instance.recordWarning(
          error,
          stackTrace: stack,
          source: 'chinese_converter.load',
        ),
      );
    }
  }

  final Map<int, int> _chars;
  final Map<String, String> _phrases;

  /// 前两个字 → 以其开头的最长词长，避免逐位置试探所有长度。
  final Map<int, int> _prefixes;
  final Set<int> _simplified;
  final Set<int> _traditional;

  /// 繁体原文里的「公里」「皇后」等字也是合法简体，逐字转换反而会改错；
  /// 整段以繁体为主时应保持原样。
  bool isTraditional(Iterable<String> texts) {
    var balance = 0;
    for (final text in texts) {
      for (final unit in text.codeUnits) {
        if (unit < 0x3400) continue;
        if (_simplified.contains(unit)) {
          balance--;
        } else if (_traditional.contains(unit)) {
          balance++;
        }
      }
    }
    return balance > 0;
  }

  /// 用于书名、错误提示等独立短文本：已是繁体，或没有任何简体专用字
  /// （如人名「里香」，无从判断简繁）时原样返回。
  String convert(String text) =>
      !text.codeUnits.any(_simplified.contains) || isTraditional([text])
      ? text
      : apply(text);

  /// 不判断原文字形，直接转换。
  String apply(String text) {
    final units = text.codeUnits;
    List<int>? output;
    var index = 0;
    while (index < units.length) {
      final unit = units[index];
      if (unit < 0x3400) {
        index++;
        continue;
      }
      var length = 1;
      if (index + 1 < units.length) {
        final longest = _prefixes[unit << 16 | units[index + 1]] ?? 0;
        for (
          var size = math.min(longest, units.length - index);
          size >= 2;
          size--
        ) {
          final value = _phrases[text.substring(index, index + size)];
          if (value == null) continue;
          length = size;
          if (value.isNotEmpty) {
            (output ??= List.of(units)).setAll(index, value.codeUnits);
            index += size;
            length = 0;
          }
          break;
        }
      }
      for (final end = index + length; index < end; index++) {
        final value = _chars[units[index]];
        if (value != null && value != units[index]) {
          (output ??= List.of(units))[index] = value;
        }
      }
    }
    return output == null ? text : String.fromCharCodes(output);
  }
}
