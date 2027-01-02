# 分支客制清单

`dev` 是 `navishachiku/kira`（fork 自 `caolib/kira`）的开发分支。这里记录它相对上游 `main` 多出的客制内容与维护规则；清单以分支实际改动为准，增删客制时同步更新。

实际差异随时可查：

```bash
git fetch https://github.com/caolib/kira +refs/heads/main:refs/remotes/upstream/main
git diff --stat $(git merge-base HEAD upstream/main) HEAD
```

## 分支规则

- 客制内容只放 `dev`，只推送到这个分支。fork 的 `main` 保持与上游一致，不把本分支合并进去，方便同步时区分两边改动。
- 旧名 `iphone-duo-xcode27` 只作留存，不再推送。
- 不推 `main`、不打 tag、不改动上游仓库。开 PR、Issue 等对外动作先问维护者；给上游的 PR 先给草稿确认，并剔除仅供本分支使用的内容（见文末）。
- 改动攒在一起，全部改完并测过再推一次、构建一版；每次推送都会自动构建 IPA。纯文档提交在提交信息末尾加 `[skip ci]`。
- 同一个错误修两次仍未解决，就停下来汇报，不继续试。
- 提交格式沿用 `CLAUDE.md`，不加 AI 署名。需要构建的提交把 `pubspec.yaml` 的构建号加一，编号沿用本分支序列，不用上游的。
- `COPY_AUTH_KEY` 在 fork 中刻意未设置，拷贝漫画没有数据属正常，不需要处理。
- 界面位置、交互样式等可见改动优先采用 Apple 官方 API 与设计规范，不自造替代方案。

## 同步上游的规则

**上游改动与客制内容冲突时，不得直接用上游版本覆盖，也不得自行取舍。** 先停下来向维护者说明冲突在哪里、两边各是什么效果，并给出可选方案与建议，得到决定后再合并。

1. 只被要求了解上游更新时，只读取与汇报，不合并、不推送；当前版本由维护者测过没问题，再开始同步。
2. 抓取上游后先看提交与差异，用 `git merge-tree --write-tree --name-only HEAD upstream/main` 列出冲突，此时不改动工作区。
3. 逐项对照下方清单，区分：
   - **机械冲突**：import 顺序、构建号、生成的本地化文件等，两边内容都能完整保留，可直接处理。
   - **内容冲突**：功能、界面、默认值、文案或交互两边不同，或上游重构、移除了客制所依赖的代码，必须先询问。
4. 没有文字冲突不代表没有影响：上游改了清单中的文件或同一功能时，也要核对效果；发现客制会失效或改变，同样先询问。
5. 用 merge 合入，不改写已推送的历史。
6. 合并后逐文件确认客制改动仍在，跑静态分析与相关测试，涉及界面时用 iPhone Duo 内屏、外屏的横竖尺寸检查版面，再推送。

## 客制清单

### 1. iPhone Duo 适配

- **效果**：竖排姿态下主导航、返回键、页面图标与浮动按钮进入系统侧栏，放不下的图标收进「更多」；网格、双栏、对话框与工具栏避开折痕；书本姿态翻页阅读自动双页；状态栏文字颜色随页面恢复。
- **原生**：`ios/Runner/DuoDisplayChannel.swift`、`ios/Runner/AppDelegate.swift`、`ios/Runner/Info.plist`。
- **核心**：`lib/utils/duo_display.dart`（`DuoDisplay`、`DuoDisplayService`）、`lib/widgets/duo_display_scope.dart`（`DuoDisplayRoot`、`DuoPageFrame`、`DuoSideFloating`、`FoldAwareBar` 等）、`lib/widgets/fold_aware_grid.dart`（`FoldAwareGridDelegate`）。
- **接入点**：`lib/main.dart`、`lib/routing/main_shell.dart`、`lib/routing/app_router.dart`，以及 `lib/pages/` 下各页面的 AppBar、网格和浮动按钮。页面接入分散，同步时最容易丢失。
- **测试**：`test/utils/duo_display_test.dart`、`test/widgets/duo_display_scope_test.dart`、`test/routing/main_shell_test.dart`。

### 2. 漫画单双页自适应

- **效果**：「自适应」开关按屏幕状态决定单页或双页；折叠设备可分别设置内屏、外屏的直立与横放，外屏默认单页；普通手机与平板只显示直立、横放。
- **文件**：`lib/models/reader_settings.dart`、`lib/utils/screen_posture.dart`（`ScreenPosture`、`FoldableDevice`）、`lib/utils/double_page_layout.dart`、`lib/pages/reader/reader_settings_panel.dart`、`lib/pages/reader/reader_double_page.dart`、`lib/pages/reader_page.dart`。
- **偏好键**：`reader_adaptive_page`、`reader_adaptive_double_*`。

### 3. 漫画仿真翻页

- **效果**：「仿真翻页」开关，默认关闭；三个翻页方向都适用，双页时绕书脊翻半页。
- **文件**：`lib/widgets/novel_page_curl.dart`（`PageCurlItem`，与小说共用）、`lib/pages/reader/reader_page_mode.dart`、`lib/pages/reader/reader_double_page.dart`。
- **偏好键**：`reader_realistic_page_turn`。
- **注意**：裁切不使用 `Path.combine`，双页活页落定前先摆正；改回去会重新出现闪烁与页角错位。
- **测试**：`test/widgets/novel_page_curl_test.dart`、`test/pages/reader/reader_double_page_test.dart`。

### 4. 小说竖排与翻页方向

- **效果**：「横排 / 竖排」与「翻页方向」（自动、左到右、右到左、上到下），滚动与翻页模式都支持。
- **文件**：`lib/pages/novel_reader/novel_vertical_text.dart`、`lib/models/novel_reader_settings.dart`（`verticalText`、`pageDirection`）、`lib/pages/novel_reader/`、`lib/pages/novel_reader_page.dart` 与 `lib/pages/novel_reader_page_parts/`。
- **测试**：`test/pages/novel_reader/novel_vertical_text_test.dart`、`test/pages/novel_reader_page_paged_test.dart`、`test/pages/novel_reader_page_turn_test.dart`、`test/pages/novel_reader_settings_sheet_test.dart`。

### 5. 小说简体转繁体

- **效果**：「简体转繁体」开关，离线转换正文、书名、目录与简介；缓存、下载、进度与搜索仍保存原文。
- **文件**：`lib/utils/chinese_converter.dart`、`lib/utils/novel_traditional.dart`（`NovelTraditional`、`NovelTextScope`）、`assets/opencc/`、`scripts/build_opencc_dictionary.py`、`lib/models/novel_reader_settings.dart`（`convertToTraditional`）。
- **测试**：`test/utils/chinese_converter_test.dart`。

### 6. 完整繁体中文界面

- **效果**：台湾、香港、澳门地区自动使用繁体；错误原因、通知、公告、AI 默认提示词与系统权限说明都有繁体，用台湾用语。
- **文件**：`lib/utils/app_locale.dart`、`lib/l10n/app_zh.arb`、`lib/l10n/app_zh_Hant.arb`、`lib/utils/network_error.dart`、`lib/api/ai_api.dart`、`ios/Runner/zh-Hant.lproj/`、`ios/Runner/zh-Hans.lproj/`、Android 的 `NovelTtsMediaService.kt`。
- **注意**：上游新增的硬编码简体文案要补上繁体；上游改了本分支调整过的繁体用词时先询问。
- **测试**：`test/utils/app_locale_test.dart`。

### 7. 详情页收藏按钮

- **效果**：漫画与小说共用同一颗按钮，文字固定「收藏」，实心爱心与深色底表示已收藏，切换时尺寸不变。
- **文件**：`lib/widgets/collect_button.dart`（`CollectButton`）、`lib/pages/comic_detail/comic_detail_build.dart`、`lib/pages/novel_detail_page_parts/view.dart`。
- **测试**：`test/widgets/collect_button_test.dart`。

### 8. 设置备份

第 2–5 项的设置都随备份保存，漫画设置登记在 `lib/backup/backup_category.dart` 的 `BackupSchema`，小说设置随 `NovelReaderSettings` 整体序列化。同步上游的备份或设置改动时确认没有漏项，回归见 `test/utils/settings_backup_test.dart`。

### 9. iOS 构建

- **工具链**：Xcode 27.2、最低 iOS 15，Flutter 版本见 `.flutter-version`；相关改动在 `.github/workflows/build-ios-package.yml`、`ios/Podfile`、`ios/Runner.xcodeproj/`、`scripts/ios_ci.py`、`scripts/ios_simulator.py`、`scripts/package_ios.py`。降低 SDK 版本会让 App 在 iPhone Duo 上退回兼容模式。
- **应用图标**：图标目录改为单一 1024 源图，由 Xcode 生成各尺寸。

## 仅供本分支使用

给上游提 PR 时剔除：

- `.github/workflows/duo-build.yml`：推送后自动构建未签名 IPA，发布到 `ios-build` 预发布；分不到 Mac 机器时自动重新排队，新推送取代旧构建。
- `integration_test/duo_capture_app.dart`、`scripts/duo_capture.sh`：模拟器逐姿态截图。
- 本文件，以及 `CLAUDE.md` 的「分支客制」一节。
