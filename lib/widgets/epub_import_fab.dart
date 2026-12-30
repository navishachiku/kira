import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_icon_sizes.dart';
import '../theme/app_typography.dart';
import 'duo_display_scope.dart';

class EpubImportFab extends StatelessWidget {
  const EpubImportFab({
    super.key,
    required this.onPressed,
    this.importing = false,
  });

  static const bottomSlack = 88.0;

  final VoidCallback? onPressed;
  final bool importing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const heroTag = 'epub_import';
    final tooltip = importing ? l10n.epubImporting : l10n.epubImportBook;
    final Widget icon = importing
        ? const SizedBox.square(
            dimension: AppIconSize.lg,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.library_add_outlined, size: AppIconSize.lg);
    final extended = FloatingActionButton.extended(
      heroTag: heroTag,
      onPressed: onPressed,
      tooltip: tooltip,
      icon: icon,
      label: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width / 2,
        ),
        child: Text(
          l10n.epubImportBook,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.fabLabel(Theme.of(context).textTheme),
        ),
      ),
    );
    return DuoSideFloating(
      child: DuoFloatingLabel(
        extended: extended,
        icon: icon,
        label: l10n.epubImportBook,
        heroTag: heroTag,
        onPressed: onPressed,
        tooltip: tooltip,
      ),
    );
  }
}
