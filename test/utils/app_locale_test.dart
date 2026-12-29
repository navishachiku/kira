import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' show Builder, MaterialApp, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:kira/api/novel/novel_api.dart';
import 'package:kira/l10n/app_localizations.dart';
import 'package:kira/models/user_manager.dart';
import 'package:kira/utils/app_locale.dart';
import 'package:kira/utils/chinese_converter.dart';
import 'package:kira/utils/network_error.dart';
import 'package:kira/utils/novel_tts/novel_tts_voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final converter = ChineseConverter.parse(
    File('assets/opencc/s2tw.txt').readAsStringSync(),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ChineseConverter.instance = converter;
    await UserManager().setLocale('zh-Hant');
  });
  tearDown(() async {
    ChineseConverter.instance = null;
    await UserManager().setLocale('');
  });

  test('系统语言按字形、再按地区判定简繁', () {
    Locale zh([String? script, String? country]) => Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: script,
      countryCode: country,
    );
    for (final locale in [
      zh('Hant'),
      zh('Hant', 'TW'),
      zh(null, 'TW'),
      zh(null, 'HK'),
      zh(null, 'MO'),
    ]) {
      expect(AppLocale.fromSystem([locale]), AppLocale.traditional);
      expect(
        AppLocale.fromSystem([const Locale('en'), locale]),
        AppLocale.traditional,
      );
    }
    for (final locale in [
      zh(),
      zh('Hans', 'TW'),
      zh(null, 'CN'),
      const Locale('ja'),
    ]) {
      expect(AppLocale.fromSystem([locale]), AppLocale.simplified);
    }
    expect(AppLocale.fromSystem(null), AppLocale.simplified);
  });

  testWidgets('应用跟随台湾地区系统语言显示繁体', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'TW')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: (locales, _) =>
            AppLocale.fromSystem(locales),
        home: Builder(
          builder: (context) =>
              Text(AppLocalizations.of(context)!.statsSettings),
        ),
      ),
    );
    expect(find.text('閱讀統計設定'), findsOneWidget);
  });

  test('繁体界面下错误原因用台湾用语，简体界面不变', () async {
    const error = NovelIdentityChangedException();
    expect(novelErrorMessage(error), '拷貝帳號或線路已變更，請重新載入');
    expect(
      NetworkError.message(StateError('小说下载队列保存失败')),
      'Bad state: 小說下載佇列儲存失敗',
    );
    expect(AppLocale.text('网络连接失败，服务器响应超时'), '網路連線失敗，伺服器回應逾時');
    expect(AppLocale.text('網絡連接失敗'), '網絡連接失敗');
    await UserManager().setLocale('zh');
    expect(novelErrorMessage(error), '拷贝账号或线路已变更，请重新加载');
  });

  test('code 210 的完整响应体不转换', () {
    final request = RequestOptions(path: '/');
    const body = {'code': 210, 'message': '用户请求过于频繁'};
    expect(
      NetworkError.message(
        DioException(
          requestOptions: request,
          response: Response(
            requestOptions: request,
            statusCode: 200,
            data: body,
          ),
        ),
      ),
      jsonEncode(body),
    );
    expect(
      novelErrorMessage(const NovelApiException('用户请求过于频繁', code: 210)),
      '用户请求过于频繁',
    );
  });

  test('听书声音说明可完整转为繁体', () {
    for (final voice in NovelTtsVoice.presets) {
      final text = AppLocale.text(voice.description);
      expect(converter.convert(text), text);
    }
    expect(AppLocale.text('普通话 · 温暖女声'), '普通話 · 溫暖女聲');
  });

  test('简繁文案键一致，繁体文案无简体字与大陆用语', () {
    Map<String, dynamic> arb(String name) {
      final json =
          jsonDecode(File('lib/l10n/$name.arb').readAsStringSync())
              as Map<String, dynamic>;
      json.removeWhere((key, _) => key.startsWith('@'));
      return json;
    }

    final simplified = arb('app_zh');
    final traditional = arb('app_zh_Hant');
    expect(traditional.keys.toSet(), simplified.keys.toSet());
    final wording = RegExp('屏蔽|網絡|默認|加載|緩存|服務器|設置|登錄|搜索|屏幕|鏈接|(?<!音)調試|密鑰|匿名用戶|批量');
    for (final MapEntry(:key, :value) in traditional.entries) {
      final text = value as String;
      expect(wording.hasMatch(text), isFalse, reason: '$key: $text');
      // 单字判断：该字存在简体专用写法即为漏译。
      final leftover = text.split('').where((c) => converter.convert(c) != c);
      expect(leftover, isEmpty, reason: '$key: $text');
    }
  });
}
