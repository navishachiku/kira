import 'dart:async';
import 'dart:ui' show Locale, PlatformDispatcher;

import '../l10n/app_localizations.dart';
import '../models/user_manager.dart';
import 'chinese_converter.dart';

/// 界面语言的唯一判定：应用内选择优先，否则跟随系统。
abstract final class AppLocale {
  static const simplified = Locale('zh');
  static const traditional = Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
  );

  /// 只写地区不写字形的 `zh_TW` / `zh_HK` / `zh_MO` 也是繁体；Flutter 默认
  /// 匹配会把它们归到简体。
  static Locale fromSystem(Iterable<Locale>? locales) {
    for (final locale in locales ?? const <Locale>[]) {
      if (locale.languageCode != 'zh') continue;
      final script = locale.scriptCode;
      if (script != null) return script == 'Hant' ? traditional : simplified;
      return const {
            'TW',
            'HK',
            'MO',
          }.contains(locale.countryCode?.toUpperCase())
          ? traditional
          : simplified;
    }
    return simplified;
  }

  static Locale get current => switch (UserManager().locale) {
    'zh' => simplified,
    'zh-Hant' => traditional,
    _ => fromSystem(PlatformDispatcher.instance.locales),
  };

  static bool get isTraditional => current == traditional;

  /// 供没有 `BuildContext` 的地方使用。
  static AppLocalizations get l10n => lookupAppLocalizations(current);

  /// 应用自身产生、不在 ARB 里的简体文本（异常原因、公告等）在繁体界面按
  /// 台湾用语显示。只用于展示，不用于日志、比较或保存。
  ///
  /// 服务器原始响应体需要原样给用户排查，含 JSON 时不转换。
  static String text(String raw) {
    if (raw.isEmpty || !isTraditional || raw.contains('{"')) return raw;
    final converter = ChineseConverter.instance;
    if (converter == null) {
      unawaited(ChineseConverter.warmUp());
      return raw;
    }
    if (converter.isTraditional([raw])) return raw;
    return converter.apply(
      raw.replaceAllMapped(_termPattern, (match) => _terms[match[0]]!),
    );
  }

  /// 与 `app_zh_Hant.arb` 用词一致；词库只换字形，不换用语。
  static const _terms = {
    '自定义': '自訂',
    '账': '帳',
    '用户': '使用者',
    '客户端': '用戶端',
    '服务器': '伺服器',
    '网络': '網路',
    '网页': '網頁',
    '默认': '預設',
    '设置': '設定',
    '登录': '登入',
    '登陆': '登入',
    '文件夹': '資料夾',
    '文件': '檔案',
    '元数据': '中繼資料',
    '数据': '資料',
    '信息': '資訊',
    '加载': '載入',
    '缓存': '快取',
    '存储': '儲存',
    '保存': '儲存',
    '搜索': '搜尋',
    '屏幕': '螢幕',
    '不支持': '不支援',
    '支持': '支援',
    '刷新': '重新整理',
    '队列': '佇列',
    '链接': '連結',
    '连接': '連線',
    '接口': '介面',
    '响应': '回應',
    '超时': '逾時',
    '校验': '驗證',
    '鉴权': '驗證',
    '握手': '交握',
    '音频': '音訊',
    '视频': '影片',
    '字节': '位元組',
    '字符': '字元',
    '回滚': '復原',
    '导入': '匯入',
    '导出': '匯出',
    '批量': '批次',
    '添加': '新增',
    '优化': '最佳化',
    '软件': '軟體',
    '应用程序': '應用程式',
    '插件': '外掛',
    '兼容': '相容',
    '反馈': '回饋',
    '对象': '物件',
    '剪贴板': '剪貼簿',
    '主页': '首頁',
    '图标': '圖示',
  };

  static final _termPattern = RegExp(
    (_terms.keys.toList()..sort((a, b) => b.length - a.length)).join('|'),
  );
}
