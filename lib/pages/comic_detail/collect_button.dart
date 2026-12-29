import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_icon_sizes.dart';

/// 收藏切换按钮：文字固定，用实心爱心与深色底表示已收藏，切换时尺寸不变。
///
/// 用爱心区分「收藏」（服务端）与右上角的「书签」（本地）。
class ComicCollectButton extends StatelessWidget {
  const ComicCollectButton({
    super.key,
    required this.collected,
    required this.onPressed,
    this.style,
  });

  final bool collected;
  final VoidCallback? onPressed;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final icon = Icon(
      collected ? Icons.favorite : Icons.favorite_border,
      size: AppIconSize.md,
    );
    final label = Text(
      l10n.collectButton,
      semanticsLabel: collected ? l10n.alreadyCollectedLabel : null,
      maxLines: 1,
      softWrap: false,
    );
    return collected
        ? FilledButton.icon(
            onPressed: onPressed,
            style: style,
            icon: icon,
            label: label,
          )
        : FilledButton.tonalIcon(
            onPressed: onPressed,
            style: style,
            icon: icon,
            label: label,
          );
  }
}
