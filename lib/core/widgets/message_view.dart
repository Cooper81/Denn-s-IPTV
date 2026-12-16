import '../l10n/l10n.dart';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'app_button.dart';

/// Hinweis anstelle eines Inhalts, zum Beispiel bei leeren Listen oder Fehlern.
class MessageView extends StatelessWidget {
  const MessageView(this.text, {super.key, this.icon, this.onRetry});

  final String text;
  final IconData? icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 40, color: AppColors.textMuted),
            const SizedBox(height: 12),
          ],
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, color: AppColors.textMuted),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            AppButton(
              label: tr('Erneut versuchen'),
              autofocus: true,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    ),
  );
}
