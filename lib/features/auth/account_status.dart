import '../../core/l10n/l10n.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/profile_repository.dart';

/// Kontodaten in lesbarer Form.
extension AccountText on Profile {
  String get statusText {
    if (isExpired) return tr('Abgelaufen');
    return switch (status.toLowerCase()) {
      'active' => isTrial ? tr('Testzugang') : tr('Aktiv'),
      'expired' => tr('Abgelaufen'),
      'banned' => tr('Gesperrt'),
      'disabled' => tr('Deaktiviert'),
      _ => status,
    };
  }

  Color get statusColor {
    if (!isUsable) return AppColors.error;
    final remaining = expiresAt?.difference(DateTime.now());
    return remaining != null && remaining.inDays < 7
        ? AppColors.warning
        : AppColors.success;
  }

  String get expiryText => switch (expiresAt) {
    null => tr('Unbegrenzt'),
    final date => DateFormat('dd.MM.yyyy').format(date.toLocal()),
  };

  String get connectionsText => maxConnections == 0
      ? tr('{0} aktiv', [activeConnections])
      : tr('{0} von {1}', [activeConnections, maxConnections]);

  String get serverHost => Uri.tryParse(serverUrl)?.host ?? serverUrl;
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.profile, {super.key});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final color = profile.statusColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          profile.statusText,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
