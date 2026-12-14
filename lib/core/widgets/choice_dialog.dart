import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'focus_card.dart';

/// Auswahl aus einer kurzen Liste. Der aktuelle Wert ist vorausgewählt.
Future<T?> choose<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  required T selected,
}) => showDialog<T>(
  context: context,
  builder: (context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final MapEntry(:key, :value) in options.entries)
              FocusCard(
                autofocus: key == selected,
                focusedScale: 1.02,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                color: key == selected
                    ? AppColors.accent
                    : AppColors.surfaceHigh,
                onTap: () => Navigator.pop(context, key),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    value,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  ),
);
