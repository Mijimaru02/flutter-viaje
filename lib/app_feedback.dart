import 'package:flutter/material.dart';

void showErrorBanner(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..clearMaterialBanners();
  final colors = Theme.of(context).colorScheme;

  messenger.showMaterialBanner(
    MaterialBanner(
      backgroundColor: colors.errorContainer,
      leading: Icon(Icons.error_outline, color: colors.onErrorContainer),
      content: Text(message, style: TextStyle(color: colors.onErrorContainer)),
      actions: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: messenger.hideCurrentMaterialBanner,
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}
