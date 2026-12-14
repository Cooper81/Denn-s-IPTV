import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../auth/account_status.dart';
import '../auth/profiles_screen.dart';
import '../parental/categories_screen.dart';
import '../parental/pin_dialog.dart';
import '../update/update_dialog.dart';
import 'about_screen.dart';

Future<void> openSettings(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
);

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider).value;
    return AppPage(
      title: 'Einstellungen',
      child: profile == null
          ? const SizedBox.shrink()
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                // Keine ListView: Sie baut Abschnitte erst kurz vor dem
                // Sichtbarwerden, die Fernbedienung fände sie dann nicht.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      _AccountSection(profile),
                      const _CatalogSection(),
                      const _ParentalSection(),
                      const _AppSection(),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: AppColors.surface,
      borderRadius: AppTheme.radius,
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );
}

class _AccountSection extends ConsumerWidget {
  const _AccountSection(this.profile);

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Section(
    title: 'Konto',
    children: [
      Row(
        children: [
          ProfileAvatar(profile.name),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${profile.username} · ${profile.serverHost}',
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          StatusBadge(profile),
        ],
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 40,
        runSpacing: 12,
        children: [
          _Fact('Gültig bis', profile.expiryText),
          _Fact('Verbindungen', profile.connectionsText),
        ],
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          AppButton(
            label: 'Profil wechseln',
            icon: Icons.switch_account_rounded,
            autofocus: true,
            onPressed: ref.read(profileRepositoryProvider).signOut,
          ),
          AppButton(
            label: 'Bearbeiten',
            icon: Icons.edit_rounded,
            onPressed: () => openLogin(context, profile: profile),
          ),
          AppButton(
            label: 'Löschen',
            icon: Icons.delete_outline_rounded,
            danger: true,
            onPressed: () => confirmDeleteProfile(context, ref, profile),
          ),
        ],
      ),
    ],
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _ParentalSection extends ConsumerWidget {
  const _ParentalSection();

  Future<void> _changePin(BuildContext context) async {
    if (await askPin(context) && context.mounted) await createPin(context);
  }

  Future<void> _removePin(BuildContext context, WidgetRef ref) async {
    if (!await askPin(context) || !context.mounted) return;
    final confirmed = await confirm(
      context,
      title: 'PIN entfernen?',
      message: 'Alle gesperrten Kategorien sind danach frei zugänglich.',
      action: 'Entfernen',
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(pinRepositoryProvider).remove();
    if (context.mounted) ref.invalidate(hasPinProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPin = ref.watch(hasPinProvider).value ?? false;
    return _Section(
      title: 'Kategorien und Jugendschutz',
      children: [
        const Text(
          'Blende Kategorien aus, die du nicht brauchst, oder sperre sie mit '
          'einer PIN. Gesperrte Titel fehlen dann auch in der Suche, in den '
          'Favoriten und unter „Weitersehen“.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AppButton(
              label: 'Kategorien verwalten',
              icon: Icons.tune_rounded,
              onPressed: () => openCategories(context),
            ),
            AppButton(
              label: hasPin ? 'PIN ändern' : 'PIN festlegen',
              icon: Icons.lock_rounded,
              onPressed: () => _changePin(context),
            ),
            if (hasPin)
              AppButton(
                label: 'PIN entfernen',
                icon: Icons.lock_open_rounded,
                danger: true,
                onPressed: () => _removePin(context, ref),
              ),
          ],
        ),
      ],
    );
  }
}

class _AppSection extends StatelessWidget {
  const _AppSection();

  @override
  Widget build(BuildContext context) => _Section(
    title: 'App',
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          AppButton(
            label: 'Nach Updates suchen',
            icon: Icons.system_update_rounded,
            onPressed: () => checkForUpdate(context),
          ),
          AppButton(
            label: 'Über ${AppInfo.name}',
            icon: Icons.info_outline_rounded,
            onPressed: () => openAbout(context),
          ),
        ],
      ),
    ],
  );
}

class _CatalogSection extends ConsumerWidget {
  const _CatalogSection();

  static const _names = {
    MediaKind.live: 'Sender',
    MediaKind.movie: 'Filme',
    MediaKind.series: 'Serien',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(catalogSyncControllerProvider);
    return _Section(
      title: 'Senderliste und Mediathek',
      children: [
        const Text(
          'Sender, Filme und Serien werden beim Start aktualisiert, wenn sie '
          'älter als 12 Stunden sind.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        for (final MapEntry(:key, :value) in status.errors.entries)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${_names[key]}: $value',
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton(
            label: status.isRunning
                ? 'Lädt ${_names[status.pending.first]} …'
                : 'Jetzt aktualisieren',
            icon: Icons.refresh_rounded,
            busy: status.isRunning,
            onPressed: ref.read(catalogSyncControllerProvider.notifier).refresh,
          ),
        ),
      ],
    );
  }
}
