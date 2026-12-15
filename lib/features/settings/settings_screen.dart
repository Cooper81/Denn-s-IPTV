import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../auth/account_status.dart';
import '../auth/profiles_screen.dart';
import '../catalog/catalog_providers.dart';
import '../downloads/cover_key_dialog.dart';
import '../downloads/download_folder.dart';
import '../downloads/downloads_screen.dart';
import '../recordings/recording_folder.dart';
import '../recordings/recording_providers.dart';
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
                // Keine ListView: Sie baut Einträge erst kurz vor dem
                // Sichtbarwerden, die Fernbedienung fände sie dann nicht.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      const _Header('Konto'),
                      ..._account(context, ref, profile),
                      const _Header('Wiedergabe'),
                      ..._playback(context, ref),
                      const _Header('Favoriten'),
                      ..._favorites(context, ref),
                      const _Header('Downloads, Aufnahmen und NAS'),
                      ..._downloads(context, ref),
                      const _Header('Handy als Fernbedienung'),
                      ..._remote(context, ref),
                      const _Header('Kindersicherung und Kategorien'),
                      ..._parental(context, ref),
                      const _Header('Info'),
                      ..._info(context),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// Kleine Überschrift über einer Gruppe von Einstellungen.
class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: Color(0xFFA78BFA),
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );
}

/// Eine Einstellung: Symbol, Titel, Erklärung und rechts optional ein
/// Schalter. Bedienbar mit Touch, Maus und Fernbedienung.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.switchValue,
    this.autofocus = false,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onPressed;

  /// Gesetzt: Die Kachel zeigt rechts einen Schalter mit diesem Zustand.
  final bool? switchValue;
  final bool autofocus;
  final bool danger;

  @override
  Widget build(BuildContext context) => FocusCard(
    autofocus: autofocus,
    focusedScale: 1.01,
    borderRadius: const BorderRadius.all(Radius.circular(16)),
    onTap: onPressed,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        spacing: 16,
        children: [
          Icon(
            icon,
            size: 22,
            color: danger ? AppColors.error : AppColors.textMuted,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: danger ? AppColors.error : null,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
          if (switchValue != null) _Switch(switchValue!),
        ],
      ),
    ),
  );
}

class _Switch extends StatelessWidget {
  const _Switch(this.on);

  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 50,
    height: 28,
    padding: const EdgeInsets.all(3),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: BoxDecoration(
      color: on ? AppColors.mint : AppColors.outline,
      borderRadius: BorderRadius.circular(14),
    ),
    child: const DecoratedBox(
      decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: SizedBox(width: 22, height: 22),
    ),
  );
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

const _syncNames = {
  MediaKind.live: 'Sender',
  MediaKind.movie: 'Filme',
  MediaKind.series: 'Serien',
};

List<Widget> _account(BuildContext context, WidgetRef ref, Profile profile) {
  final status = ref.watch(catalogSyncControllerProvider);
  final errors = [
    for (final MapEntry(:key, :value) in status.errors.entries)
      '${_syncNames[key]}: $value',
  ];
  return [
    _Tile(
      autofocus: true,
      icon: Icons.manage_accounts_outlined,
      title: 'Profil wechseln',
      subtitle:
          '${profile.name} · ${profile.username} · ${profile.serverHost}\n'
          'Gültig bis ${profile.expiryText} · ${profile.connectionsText}',
      onPressed: ref.read(profileRepositoryProvider).signOut,
    ),
    _Tile(
      icon: Icons.edit_outlined,
      title: 'Profil bearbeiten',
      subtitle: 'Adresse, Benutzername oder Passwort ändern',
      onPressed: () => openLogin(context, profile: profile),
    ),
    _Tile(
      icon: Icons.delete_outline_rounded,
      title: 'Profil löschen',
      danger: true,
      onPressed: () => confirmDeleteProfile(context, ref, profile),
    ),
    _Tile(
      icon: Icons.sync_rounded,
      title: 'Senderliste & Mediathek aktualisieren',
      subtitle: status.isRunning
          ? 'Lädt ${_syncNames[status.pending.first]} …'
          : errors.isNotEmpty
          ? errors.join('\n')
          : 'Beim Start, wenn die Daten älter als 12 Stunden sind',
      onPressed: status.isRunning
          ? () {}
          : ref.read(catalogSyncControllerProvider.notifier).refresh,
    ),
  ];
}

const _brightness = ['Sehr dunkel', 'Dunkel', 'Normal', 'Hell', 'Sehr hell'];

List<Widget> _playback(BuildContext context, WidgetRef ref) {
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

  const introChoices = [30, 60, 85, 90, 120];
  return [
    _Tile(
      icon: Icons.memory_rounded,
      title: 'Decoder',
      subtitle: '${settings.decoder.label}. Bei Bildfehlern oder schwarzem '
          'Bild den Software-Decoder wählen.',
      onPressed: () => pick(
        'Decoder',
        {for (final d in VideoDecoder.values) d: d.label},
        settings.decoder,
        (s, v) => s.copyWith(decoder: v),
      ),
    ),
    _Tile(
      icon: Icons.settings_input_antenna_rounded,
      title: 'Live-Stream-Format',
      subtitle: '${settings.liveFormat.label}. Stockt ein Sender im WLAN, '
          'probiere HLS.',
      onPressed: () => pick(
        'Live-Format',
        {for (final f in LiveFormat.values) f: f.label},
        settings.liveFormat,
        (s, v) => s.copyWith(liveFormat: v),
      ),
    ),
    _Tile(
      icon: Icons.skip_next_rounded,
      title: 'Nächste Folge automatisch abspielen',
      switchValue: settings.autoNext,
      onPressed: () =>
          controller.change(settings.copyWith(autoNext: !settings.autoNext)),
    ),
    _Tile(
      icon: Icons.brightness_6_rounded,
      title: 'Helligkeit des Hintergrunds',
      subtitle:
          '${_brightness[settings.backdropBrightness]}  '
          '${'●' * (settings.backdropBrightness + 1)}'
          '${'○' * (4 - settings.backdropBrightness)}',
      onPressed: () => pick(
        'Helligkeit des Hintergrunds',
        {for (final (i, n) in _brightness.indexed) i: n},
        settings.backdropBrightness,
        (s, v) => s.copyWith(backdropBrightness: v),
      ),
    ),
    _Tile(
      icon: Icons.fast_forward_rounded,
      title: '„Intro überspringen“ springt',
      subtitle: '${settings.introSkipSeconds} Sekunden vor',
      onPressed: () => pick(
        'Intro überspringen',
        {for (final s in introChoices) s: '$s Sekunden'},
        introChoices.contains(settings.introSkipSeconds)
            ? settings.introSkipSeconds
            : 85,
        (s, v) => s.copyWith(introSkipSeconds: v),
      ),
    ),
  ];
}

Future<void> _restore(
  BuildContext context,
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
  if (!context.mounted) return;
  if (text == null) return _say(context, missing);
  final result = await ref.restoreBackup(text);
  if (!context.mounted) return;
  _say(
    context,
    result == null
        ? 'Das ist keine Sicherung von Denn\'s IPTV.'
        : '${result.favorites} Favoriten und ${result.folders} Ordner '
              'eingespielt.',
  );
}

List<Widget> _favorites(BuildContext context, WidgetRef ref) {
  final folders = ref.watch(foldersProvider).value?.length ?? 0;
  return [
    _Tile(
      icon: Icons.folder_special_rounded,
      title: 'Favoriten & Ordner',
      subtitle: folders == 0
          ? 'Sortiere Sender, Filme und Serien in eigene Ordner'
          : '$folders Ordner neben den Kategorien',
      onPressed: () => manageFolders(context, ref),
    ),
    _Tile(
      icon: Icons.file_download_rounded,
      title: 'In Datei sichern',
      subtitle: 'Favoriten und Ordner als Datei speichern',
      onPressed: () async {
        final text = await ref.createBackup();
        try {
          final file = await ref.read(backupFileProvider)();
          await file.writeAsString(text);
          if (context.mounted) _say(context, 'Gesichert in ${file.path}');
        } on Object {
          if (context.mounted) {
            _say(context, 'Die Datei konnte nicht geschrieben werden.');
          }
        }
      },
    ),
    _Tile(
      icon: Icons.file_upload_rounded,
      title: 'Aus Datei einspielen',
      subtitle: 'Die zuletzt gesicherte Datei laden',
      onPressed: () => _restore(context, ref, () async {
        final file = await ref.read(backupFileProvider)();
        return await file.exists() ? file.readAsString() : null;
      }, 'Keine Sicherung gefunden.'),
    ),
    _Tile(
      icon: Icons.content_copy_rounded,
      title: 'In Zwischenablage kopieren',
      subtitle: 'Zum Einspielen auf einem anderen Gerät',
      onPressed: () async {
        await ref.read(clipboardProvider).write(await ref.createBackup());
        if (context.mounted) {
          _say(context, 'Kopiert. Auf dem anderen Gerät einspielen.');
        }
      },
    ),
    _Tile(
      icon: Icons.content_paste_rounded,
      title: 'Aus Zwischenablage einspielen',
      subtitle: 'Eine kopierte Sicherung laden',
      onPressed: () => _restore(
        context,
        ref,
        ref.read(clipboardProvider).read,
        'Die Zwischenablage ist leer.',
      ),
    ),
  ];
}

List<Widget> _downloads(BuildContext context, WidgetRef ref) {
  final folder = ref.watch(downloadFolderLabelProvider).value ?? '…';
  final onNas = ref.watch(nasDownloadTargetProvider).value != null;
  Future<void> show(Future<String?> action) async {
    final message = await action;
    if (message != null && context.mounted) _say(context, message);
  }

  return [
    _Tile(
      icon: Icons.folder_open_rounded,
      title: 'Download-Ziel',
      subtitle: folder,
      onPressed: () => unawaited(show(chooseDownloadFolder(context, ref))),
    ),
    if (onNas) ...[
      _Tile(
        icon: Icons.movie_outlined,
        title: 'Ordner für Filme',
        subtitle: 'Auf dem NAS ändern',
        onPressed: () =>
            unawaited(show(changeNasFolder(context, ref, series: false))),
      ),
      _Tile(
        icon: Icons.tv_rounded,
        title: 'Ordner für Serien',
        subtitle: 'Auf dem NAS ändern, jede Serie bekommt einen Unterordner',
        onPressed: () =>
            unawaited(show(changeNasFolder(context, ref, series: true))),
      ),
    ],
    _Tile(
      icon: Icons.image_search_rounded,
      title: 'Cover aus dem Internet',
      subtitle: (ref.watch(hasTmdbKeyProvider).value ?? false)
          ? 'Filme und Serien über TMDB, Serien auch über TVmaze'
          : 'Serien automatisch. Für Filme einen TMDB-Schlüssel eintragen',
      onPressed: () => unawaited(show(editCoverKey(context, ref))),
    ),
    _Tile(
      icon: Icons.download_rounded,
      title: 'Downloads',
      subtitle: 'Geladene Filme und Folgen ansehen',
      onPressed: () => openDownloads(context),
    ),
    _Tile(
      icon: Icons.video_file_rounded,
      title: 'Aufnahme-Ziel',
      subtitle: ref.watch(recordingFolderLabelProvider).value ?? '…',
      onPressed: () => unawaited(show(chooseRecordingFolder(context, ref))),
    ),
    if (ref.watch(nasRecordTargetProvider).value != null)
      _Tile(
        icon: Icons.folder_special_rounded,
        title: 'Ordner für Aufnahmen',
        subtitle: 'Auf dem NAS ändern',
        onPressed: () => unawaited(show(changeNasRecordFolder(context, ref))),
      ),
    _Tile(
      icon: Icons.fiber_manual_record_rounded,
      title: 'Aufnahmen',
      subtitle: 'Geplante und fertige Aufnahmen, solange die App läuft',
      onPressed: () => openRecordings(context),
    ),
    _Tile(
      icon: Icons.dns_rounded,
      title: 'NAS öffnen',
      subtitle: 'Videos von einer SMB-Freigabe im Heimnetz abspielen',
      onPressed: () => openNas(context),
    ),
  ];
}

List<Widget> _remote(BuildContext context, WidgetRef ref) {
  final remote = ref.watch(remoteProvider);
  final controller = ref.read(remoteProvider.notifier);
  return [
    _Tile(
      icon: remote == null
          ? Icons.phonelink_ring_rounded
          : Icons.phonelink_erase_rounded,
      title: remote == null ? 'Fernbedienung starten' : 'Fernbedienung beenden',
      subtitle: remote == null
          ? 'Steuerkreuz, OK, Kanal und Texteingabe vom Handy im selben WLAN'
          : 'Adresse im Handy-Browser öffnen: ${remote.url}\n'
                'PIN: ${remote.pin}',
      onPressed: () async {
        if (remote != null) return controller.stop();
        if (!await controller.start() && context.mounted) {
          _say(context, 'Kein Heimnetz gefunden. Bist du im WLAN?');
        }
      },
    ),
  ];
}

List<Widget> _parental(BuildContext context, WidgetRef ref) {
  final hasPin = ref.watch(hasPinProvider).value ?? false;

  Future<void> changePin() async {
    if (await askPin(context) && context.mounted) await createPin(context);
  }

  Future<void> removePin() async {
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

  return [
    _Tile(
      icon: Icons.category_outlined,
      title: 'Kategorien verwalten',
      subtitle: 'Ausblenden oder mit PIN sperren: Live-TV, Filme und Serien',
      onPressed: () => openCategories(context),
    ),
    _Tile(
      icon: Icons.pin_outlined,
      title: hasPin ? 'PIN ändern' : 'PIN festlegen',
      subtitle: 'Schützt gesperrte Kategorien',
      onPressed: changePin,
    ),
    if (hasPin)
      _Tile(
        icon: Icons.lock_open_rounded,
        title: 'PIN entfernen',
        danger: true,
        onPressed: removePin,
      ),
  ];
}

List<Widget> _info(BuildContext context) => [
  _Tile(
    icon: Icons.system_update_rounded,
    title: 'Nach Updates suchen',
    subtitle: 'Neue Versionen von GitHub laden und installieren',
    onPressed: () => checkForUpdate(context),
  ),
  _Tile(
    icon: Icons.info_outline_rounded,
    title: 'Über ${AppInfo.name}',
    subtitle: '${AppInfo.copyright} · MIT-Lizenz',
    onPressed: () => openAbout(context),
  ),
];
