import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../auth/account_status.dart';
import '../auth/profiles_screen.dart';
import '../catalog/catalog_providers.dart';
import '../favorites/favorites_transfer.dart';
import '../favorites/folder_dialogs.dart';
import '../parental/categories_screen.dart';
import '../nas/nas_screen.dart';
import '../recordings/recordings_screen.dart';
import '../remote/remote_controller.dart';
import '../player/player_settings.dart';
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
                      const _PlaybackSection(),
                      const _FavoritesSection(),
                      const _NasSection(),
                      const _RecordingsSection(),
                      const _RemoteSection(),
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
      color: AppColors.glass,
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

class _PlaybackSection extends ConsumerWidget {
  const _PlaybackSection();

  static const _brightness = [
    'Sehr dunkel',
    'Dunkel',
    'Normal',
    'Hell',
    'Sehr hell',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(playerSettingsProvider).value ?? const PlayerSettings();
    final controller = ref.read(playerSettingsProvider.notifier);
    Future<void> pick<T>(
      String title,
      Map<T, String> options,
      T selected,
      PlayerSettings Function(PlayerSettings, T) apply,
    ) async {
      final value = await choose(
        context,
        title: title,
        options: options,
        selected: selected,
      );
      if (value != null) controller.change(apply(settings, value));
    }

    return _Section(
      title: 'Wiedergabe und Darstellung',
      children: [
        const Text(
          'Bei Bildfehlern oder schwarzem Bild hilft der Software-Decoder. '
          'Stockt ein Live-Sender im WLAN, probiere HLS.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AppButton(
              label: 'Decoder: ${settings.decoder.label}',
              icon: Icons.memory_rounded,
              onPressed: () => pick(
                'Decoder',
                {for (final d in VideoDecoder.values) d: d.label},
                settings.decoder,
                (s, v) => s.copyWith(decoder: v),
              ),
            ),
            AppButton(
              label: 'Live-Format: ${settings.liveFormat.label}',
              icon: Icons.settings_input_antenna_rounded,
              onPressed: () => pick(
                'Live-Format',
                {for (final f in LiveFormat.values) f: f.label},
                settings.liveFormat,
                (s, v) => s.copyWith(liveFormat: v),
              ),
            ),
            AppButton(
              label: settings.autoNext
                  ? 'Nächste Folge: automatisch'
                  : 'Nächste Folge: nur auf Wunsch',
              icon: Icons.skip_next_rounded,
              onPressed: () => controller.change(
                settings.copyWith(autoNext: !settings.autoNext),
              ),
            ),
            AppButton(
              label: '„Intro“ springt ${settings.introSkipSeconds} s',
              icon: Icons.fast_forward_rounded,
              onPressed: () => pick(
                'Intro überspringen',
                {
                  for (final s in const [30, 60, 85, 90, 120])
                    s: '$s Sekunden',
                },
                const [30, 60, 85, 90, 120].contains(settings.introSkipSeconds)
                    ? settings.introSkipSeconds
                    : 85,
                (s, v) => s.copyWith(introSkipSeconds: v),
              ),
            ),
            AppButton(
              label: 'Hintergrund: ${_brightness[settings.backdropBrightness]}',
              icon: Icons.brightness_6_rounded,
              onPressed: () => pick(
                'Helligkeit des Hintergrunds',
                {for (final (i, n) in _brightness.indexed) i: n},
                settings.backdropBrightness,
                (s, v) => s.copyWith(backdropBrightness: v),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FavoritesSection extends ConsumerWidget {
  const _FavoritesSection();

  Future<void> _restore(
    void Function(String) say,
    WidgetRef ref,
    Future<String?> Function() source,
    String missing,
  ) async {
    String? text;
    try {
      text = await source();
    } on Object {
      text = null;
    }
    if (text == null) return say(missing);
    final result = await ref.restoreBackup(text);
    say(
      result == null
          ? 'Das ist keine Sicherung von Denn\'s IPTV.'
          : '${result.favorites} Favoriten und ${result.folders} Ordner '
                'eingespielt.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider).value?.length ?? 0;
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    return _Section(
      title: 'Favoriten und Ordner',
      children: [
        Text(
          folders == 0
              ? 'Sortiere Sender, Filme und Serien in eigene Ordner. Du '
                    'findest sie neben den Kategorien.'
              : '$folders ${folders == 1 ? 'Ordner' : 'Ordner'} neben den '
                    'Kategorien. Favoriten und Ordner lassen sich sichern '
                    'und auf anderen Geräten einspielen.',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AppButton(
              label: 'Ordner verwalten',
              icon: Icons.folder_special_rounded,
              onPressed: () => manageFolders(context, ref),
            ),
            AppButton(
              label: 'In Datei sichern',
              icon: Icons.file_download_rounded,
              onPressed: () async {
                final text = await ref.createBackup();
                try {
                  final file = await ref.read(backupFileProvider)();
                  await file.writeAsString(text);
                  say('Gesichert in ${file.path}');
                } on Object {
                  say('Die Datei konnte nicht geschrieben werden.');
                }
              },
            ),
            AppButton(
              label: 'Aus Datei einspielen',
              icon: Icons.file_upload_rounded,
              onPressed: () => _restore(say, ref, () async {
                final file = await ref.read(backupFileProvider)();
                return await file.exists() ? file.readAsString() : null;
              }, 'Keine Sicherung gefunden.'),
            ),
            AppButton(
              label: 'In Zwischenablage kopieren',
              icon: Icons.content_copy_rounded,
              onPressed: () async {
                await ref
                    .read(clipboardProvider)
                    .write(await ref.createBackup());
                say('Kopiert. Auf dem anderen Gerät einspielen.');
              },
            ),
            AppButton(
              label: 'Aus Zwischenablage einspielen',
              icon: Icons.content_paste_rounded,
              onPressed: () => _restore(
                say,
                ref,
                ref.read(clipboardProvider).read,
                'Die Zwischenablage ist leer.',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _NasSection extends StatelessWidget {
  const _NasSection();

  @override
  Widget build(BuildContext context) => _Section(
    title: 'NAS-Mediathek',
    children: [
      const Text(
        'Spiele eigene Videos von einem NAS oder PC im Heimnetz ab. Das '
        'funktioniert mit jeder SMB-Freigabe, in Windows als „Freigabe“ '
        'bekannt.',
        style: TextStyle(color: AppColors.textMuted),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: AppButton(
          label: 'NAS öffnen',
          icon: Icons.dns_rounded,
          onPressed: () => openNas(context),
        ),
      ),
    ],
  );
}

class _RecordingsSection extends StatelessWidget {
  const _RecordingsSection();

  @override
  Widget build(BuildContext context) => _Section(
    title: 'Aufnahmen',
    children: [
      const Text(
        'Nimm Sendungen auf, die du im TV-Guide vormerkst oder bei einem '
        'Sender mit „Jetzt aufnehmen“ startest. Aufgenommen wird nur, solange '
        'die App geöffnet ist und dein Anbieter eine freie Verbindung hat. Die '
        'Dateien liegen im Speicher des Geräts.',
        style: TextStyle(color: AppColors.textMuted),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: AppButton(
          label: 'Aufnahmen öffnen',
          icon: Icons.fiber_manual_record_rounded,
          onPressed: () => openRecordings(context),
        ),
      ),
    ],
  );
}

class _RemoteSection extends ConsumerWidget {
  const _RemoteSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(remoteProvider);
    final controller = ref.read(remoteProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    return _Section(
      title: 'Handy als Fernbedienung',
      children: [
        Text(
          remote == null
              ? 'Steuere die App vom Handy aus: Steuerkreuz, OK, Kanal und '
                    'Texteingabe. Dafür muss das Handy im selben WLAN sein.'
              : 'Öffne diese Adresse im Browser deines Handys und gib die PIN '
                    'ein. Die Verbindung endet, wenn du sie ausschaltest oder '
                    'die App schließt.',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        if (remote != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 40,
            runSpacing: 12,
            children: [
              _Fact('Adresse', remote.url),
              _Fact('PIN', remote.pin),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: AppButton(
            label: remote == null ? 'Fernbedienung starten' : 'Beenden',
            icon: remote == null
                ? Icons.phonelink_ring_rounded
                : Icons.phonelink_erase_rounded,
            onPressed: () async {
              if (remote != null) return controller.stop();
              if (!await controller.start()) {
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Kein Heimnetz gefunden. Bist du im WLAN?'),
                    ),
                  );
              }
            },
          ),
        ),
      ],
    );
  }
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
