import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import 'account_status.dart';
import 'login_screen.dart';

/// Profilauswahl, wenn niemand angemeldet ist.
class ProfilesScreen extends StatelessWidget {
  const ProfilesScreen({super.key, required this.profiles});

  final List<Profile> profiles;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Wer schaut?'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final (index, profile) in profiles.indexed)
                Padding(
                  key: ValueKey(profile.id),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ProfileRow(profile, autofocus: index == 0),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: AppButton(
                  label: tr('Profil hinzufügen'),
                  icon: Icons.add_rounded,
                  onPressed: () => openLogin(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openLogin(BuildContext context, {Profile? profile}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => LoginScreen(profile: profile)),
    );

Future<void> confirmDeleteProfile(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  // Vor der Abfrage lesen: Danach kann das Widget schon verschwunden sein.
  final repository = ref.read(profileRepositoryProvider);
  final confirmed = await confirm(
    context,
    title: tr('„{0}“ löschen?', [profile.name]),
    message: tr(
      'Zugangsdaten, Favoriten und „Weitersehen“ dieses Profils werden von diesem Gerät entfernt. Dein Konto beim Anbieter bleibt bestehen.',
    ),
    action: tr('Löschen'),
  );
  if (confirmed) await repository.delete(profile.id);
}

class _ProfileRow extends ConsumerWidget {
  const _ProfileRow(this.profile, {required this.autofocus});

  final Profile profile;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Row(
      children: [
        Expanded(
          child: FocusCard(
            autofocus: autofocus,
            focusedScale: 1.02,
            onTap: () =>
                ref.read(profileRepositoryProvider).activate(profile.id),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ProfileAvatar(profile.name),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          profile.serverHost,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                        if (narrow) ...[
                          const SizedBox(height: 6),
                          StatusBadge(profile),
                        ],
                      ],
                    ),
                  ),
                  if (!narrow) ...[
                    const SizedBox(width: 12),
                    StatusBadge(profile),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        AppIconButton(
          icon: Icons.edit_rounded,
          label: tr('{0} bearbeiten', [profile.name]),
          onPressed: () => openLogin(context, profile: profile),
        ),
        AppIconButton(
          icon: Icons.delete_outline_rounded,
          label: tr('{0} löschen', [profile.name]),
          onPressed: () => confirmDeleteProfile(context, ref, profile),
        ),
      ],
    );
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(this.name, {super.key, this.size = 48});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [AppColors.accent, AppColors.accentBright],
        ),
      ),
      child: Text(
        name.characters.first.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
