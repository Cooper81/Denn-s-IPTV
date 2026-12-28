import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/folder_repository.dart';
import '../auth/account_status.dart';
import '../auth/profiles_screen.dart';
import '../catalog/catalog_providers.dart';
import '../dashboard/dashboard_tile.dart';
import '../downloads/cover_key_dialog.dart';
import '../downloads/download_folder.dart';
import '../downloads/download_providers.dart';
import '../downloads/downloads_screen.dart';
import '../recordings/recording_folder.dart';
import '../recordings/recording_providers.dart';
import '../favorites/favorites_lan.dart';
import '../favorites/favorites_transfer.dart';
import '../favorites/folder_dialogs.dart';
import '../parental/categories_screen.dart';
import '../nas/nas_library.dart';
import '../nas/nas_screen.dart';
import '../recordings/recordings_screen.dart';
import '../player/player_settings.dart';
import '../parental/pin_dialog.dart';
import '../update/update_dialog.dart';
import 'about_screen.dart';
import 'preferences.dart';

Future<void> openSettings(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
);

/// Die Kategorien der Einstellungen, jede als Kachel wie auf der Startseite.
enum _Section {
  account('Konto', 'Profil und Senderliste', Icons.manage_accounts_rounded, [
    AppColors.cyan,
    Color(0xFF3B82F6),
  ]),
  general('Allgemein', 'Sprache und Uhrzeit', Icons.language_rounded, [
    Color(0xFF60A5FA),
    Color(0xFF6366F1),
  ]),
  playback(
    'Wiedergabe',
    'Decoder, Stream und Bild',
    Icons.play_circle_rounded,
    [AppColors.pink, AppColors.violet],
  ),
  favorites('Favoriten', 'Ordner und Sicherung', Icons.favorite_rounded, [
    Color(0xFFFB7185),
    Color(0xFFE11D48),
  ]),
  downloads('Downloads', 'Aufnahmen und NAS', Icons.download_rounded, [
    Color(0xFF34D399),
    Color(0xFF0D9488),
  ]),
  parental('Kindersicherung', 'PIN und Kategorien', Icons.lock_rounded, [
    Color(0xFFFBBF24),
    Color(0xFFF59E0B),
  ]),
  info('Info', 'Updates und Version', Icons.info_rounded, [
    Color(0xFF818CF8),
    Color(0xFF6366F1),
  ]);

  const _Section(this.title, this.subtitle, this.icon, this.colors);

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      title: tr('Einstellungen'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 14.0;
          const padding = 10.0;
          final width = (constraints.maxWidth - 2 * padding).clamp(0.0, 1100.0);
          final columns = width >= 820 ? 4 : (width >= 560 ? 3 : 2);
          final tileWidth = (width - (columns - 1) * gap) / columns;
          final tileHeight = (tileWidth * 0.62).clamp(110.0, 160.0);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(padding),
              child: SizedBox(
                width: width,
                child: Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final section in _Section.values)
                      SizedBox(
                        width: tileWidth,
                        height: tileHeight,
                        child: DashboardTile(
                          title: tr(section.title),
                          subtitle: tr(section.subtitle),
                          icon: section.icon,
                          colors: section.colors,
                          large: true,
                          autofocus: section == _Section.account,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => _SectionScreen(section),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Die Einstellungen einer Kategorie.
class _SectionScreen extends ConsumerWidget {
  const _SectionScreen(this.section);

  final _Section section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider).value;
    final tiles = profile == null
        ? const <Widget>[]
        : switch (section) {
            _Section.account => _account(context, ref, profile),
            _Section.general => _general(context, ref),
            _Section.playback => _playback(context, ref),
            _Section.favorites => _favorites(context, ref),
            _Section.downloads => _downloads(context, ref),
            _Section.parental => _parental(context, ref),
            _Section.info => _info(context),
          };
    return AppPage(
      title: tr(section.title),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          // Keine ListView: Sie baut Einträge erst kurz vor dem
          // Sichtbarwerden, die Fernbedienung fände sie dann nicht.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (final (i, tile) in tiles.indexed)
                  i == 0 && tile is _Tile ? tile.focused() : tile,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> _general(BuildContext context, WidgetRef ref) {
  final preferences =
      ref.watch(appPreferencesProvider).value ?? const AppPreferences();
  final controller = ref.read(appPreferencesProvider.notifier);
  return [
    _Tile(
      icon: Icons.translate_rounded,
      title: tr('Sprache'),
      subtitle: preferences.automaticLanguage
          ? tr(
              'Wie das System ({0})',
              [preferences.language == 'en' ? 'English' : 'Deutsch'],
            )
          : preferences.language == 'en'
          ? 'English'
          : 'Deutsch',
      onPressed: () async {
        final value = await choose<String>(
          context,
          title: tr('Sprache'),
          options: {
            'auto': tr('Wie das System'),
            'de': 'Deutsch',
            'en': 'English',
          },
          selected: preferences.automaticLanguage
              ? 'auto'
              : preferences.language,
        );
        if (value != null) await controller.setLanguage(value);
      },
    ),
    _Tile(
      icon: Icons.schedule_rounded,
      title: tr('Uhrzeit'),
      subtitle: preferences.use24h
          ? tr('24-Stunden-Anzeige')
          : tr('12-Stunden-Anzeige (AM/PM)'),
      onPressed: () async {
        final value = await choose<bool>(
          context,
          title: tr('Uhrzeit'),
          options: {
            true: tr('24-Stunden-Anzeige'),
            false: tr('12-Stunden-Anzeige (AM/PM)'),
          },
          selected: preferences.use24h,
        );
        if (value != null) await controller.setUse24h(value);
      },
    ),
    // Nur am Fernseher: Dort gibt es nur die Fernbedienung zum Blättern.
    if (ref.watch(isTvProvider))
      _Tile(
        icon: Icons.timer_outlined,
        title: tr('Kategorie automatisch laden'),
        subtitle: tr(
          'Bleibt der Fokus eine Weile auf einer Kategorie in Live-TV, wird sie geladen',
        ),
        switchValue: preferences.loadCategoryOnDwell,
        onPressed: () => unawaited(
          controller.setLoadCategoryOnDwell(!preferences.loadCategoryOnDwell),
        ),
      ),
    if (ref.watch(isTvProvider) && preferences.loadCategoryOnDwell) ...[
      _Tile(
        icon: Icons.hourglass_bottom_rounded,
        title: tr('Wartezeit für Kategorien'),
        subtitle: tr('{0} Sekunden', [preferences.dwellSeconds]),
        onPressed: () async {
          final value = await choose<int>(
            context,
            title: tr('Wartezeit für Kategorien'),
            options: {
              for (final seconds in {
                ...dwellSecondsOptions,
                preferences.dwellSeconds,
              }.toList()..sort())
                seconds: tr('{0} Sekunden', [seconds]),
            },
            selected: preferences.dwellSeconds,
          );
          if (value != null) await controller.setDwellSeconds(value);
        },
      ),
      _Tile(
        icon: Icons.open_with_rounded,
        title: tr('Cursor nach dem Laden'),
        subtitle: preferences.dwellEntersList
            ? tr('Springt in die Senderliste')
            : tr('Bleibt bei den Kategorien'),
        onPressed: () async {
          final value = await choose<bool>(
            context,
            title: tr('Cursor nach dem Laden'),
            options: {
              false: tr('Bleibt bei den Kategorien'),
              true: tr('Springt in die Senderliste'),
            },
            selected: preferences.dwellEntersList,
          );
          if (value != null) await controller.setDwellEntersList(value);
        },
      ),
    ],
  ];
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

  /// Dieselbe Kachel, die beim Öffnen den Fokus übernimmt.
  _Tile focused() => _Tile(
    icon: icon,
    title: title,
    onPressed: onPressed,
    subtitle: subtitle,
    switchValue: switchValue,
    autofocus: true,
    danger: danger,
  );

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

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  // Sofort die neue Meldung, nicht erst nach den vorigen.
  ..clearSnackBars()
  ..removeCurrentSnackBar()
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
      '${tr(_syncNames[key]!)}: ${tr(value)}',
  ];
  return [
    _Tile(
      icon: Icons.manage_accounts_outlined,
      title: tr('Profil wechseln'),
      subtitle: tr('{0} · {1} · {2}\nGültig bis {3} · {4}', [
        profile.name,
        profile.username,
        profile.serverHost,
        profile.expiryText,
        profile.connectionsText,
      ]),
      onPressed: ref.read(profileRepositoryProvider).signOut,
    ),
    _Tile(
      icon: Icons.edit_outlined,
      title: tr('Profil bearbeiten'),
      subtitle: tr('Adresse, Benutzername oder Passwort ändern'),
      onPressed: () => openLogin(context, profile: profile),
    ),
    _Tile(
      icon: Icons.delete_outline_rounded,
      title: tr('Profil löschen'),
      danger: true,
      onPressed: () => confirmDeleteProfile(context, ref, profile),
    ),
    _Tile(
      icon: Icons.sync_rounded,
      title: tr('Senderliste & Mediathek aktualisieren'),
      subtitle: status.isRunning
          ? tr('Lädt {0} …', [tr(_syncNames[status.pending.first]!)])
          : errors.isNotEmpty
          ? errors.join('\n')
          : tr('Beim Start, wenn die Daten älter als 12 Stunden sind'),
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
      subtitle: tr(
        '{0}. Bei Bildfehlern oder schwarzem Bild den Software-Decoder wählen.',
        [tr(settings.decoder.label)],
      ),
      onPressed: () => pick(
        'Decoder',
        {for (final d in VideoDecoder.values) d: tr(d.label)},
        settings.decoder,
        (s, v) => s.copyWith(decoder: v),
      ),
    ),
    _Tile(
      icon: Icons.settings_input_antenna_rounded,
      title: tr('Live-Stream-Format'),
      subtitle: tr('{0}. Stockt ein Sender im WLAN, probiere HLS.', [
        tr(settings.liveFormat.label),
      ]),
      onPressed: () => pick(
        tr('Live-Format'),
        {for (final f in LiveFormat.values) f: tr(f.label)},
        settings.liveFormat,
        (s, v) => s.copyWith(liveFormat: v),
      ),
    ),
    _Tile(
      icon: Icons.skip_next_rounded,
      title: tr('Nächste Folge automatisch abspielen'),
      switchValue: settings.autoNext,
      onPressed: () =>
          controller.change(settings.copyWith(autoNext: !settings.autoNext)),
    ),
    _Tile(
      icon: Icons.brightness_6_rounded,
      title: tr('Helligkeit des Hintergrunds'),
      subtitle:
          '${tr(_brightness[settings.backdropBrightness])}  '
          '${'●' * (settings.backdropBrightness + 1)}'
          '${'○' * (4 - settings.backdropBrightness)}',
      onPressed: () => pick(
        tr('Helligkeit des Hintergrunds'),
        {for (final (i, n) in _brightness.indexed) i: tr(n)},
        settings.backdropBrightness,
        (s, v) => s.copyWith(backdropBrightness: v),
      ),
    ),
    _Tile(
      icon: Icons.fast_forward_rounded,
      title: tr('„Intro überspringen“ springt'),
      subtitle: tr('{0} Sekunden vor', [settings.introSkipSeconds]),
      onPressed: () => pick(
        tr('Intro überspringen'),
        {
          for (final s in introChoices) s: tr('{0} Sekunden', [s]),
        },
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
  if (text == null) {
    return _say(context, missing);
  }
  final ({int favorites, int folders, int missing})? result;
  try {
    var keep = true;
    final backup = FavoritesBackup.parse(text);
    // Eine leere Sicherung darf beim Ersetzen nicht alles löschen.
    if (backup != null && backup.isEmpty) {
      if (!context.mounted) return;
      return _say(
        context,
        tr('Die Sicherung ist leer, es gibt nichts einzuspielen.'),
      );
    }
    if (backup != null && await ref.hasFavoritesOrFolders()) {
      if (!context.mounted) return;
      final choice = await choose<bool>(
        context,
        title: tr('Sollen deine Ordner und Favoriten erhalten bleiben?'),
        selected: true,
        options: {
          true: tr('Ja, behalten und ergänzen'),
          false: tr('Nein, ersetzen'),
        },
      );
      // Zurück bricht das Einspielen ab.
      if (choice == null || !context.mounted) return;
      keep = choice;
    }
    result = await ref.restoreBackup(text, keep: keep);
  } on Object {
    // Nie stumm scheitern, sonst bleibt „Suche im WLAN …“ die letzte Meldung.
    if (context.mounted) {
      _say(context, tr('Das Einspielen ist fehlgeschlagen.'));
    }
    return;
  }
  if (!context.mounted) return;
  _say(
    context,
    result == null
        ? tr('Das ist keine Sicherung von Denn\'s IPTV.')
        : [
            tr('{0} Favoriten und {1} Ordner eingespielt.', [
              result.favorites,
              result.folders,
            ]),
            if (result.missing > 0)
              tr('{0} Einträge gibt es hier nicht.', [result.missing]),
          ].join(' '),
  );
}

List<Widget> _favorites(BuildContext context, WidgetRef ref) {
  final folders = ref.watch(foldersProvider).value ?? const [];
  _Tile tile(MediaKind kind, IconData icon, String title, String hint) {
    final count = folders.where((f) => f.kind == kind).length;
    return _Tile(
      icon: icon,
      title: title,
      subtitle: count == 0
          ? hint
          : tr('{0} Ordner neben den Kategorien', [count]),
      onPressed: () => manageFolders(context, ref, kind),
    );
  }

  return [
    tile(
      MediaKind.live,
      Icons.live_tv_rounded,
      tr('Live-TV-Ordner'),
      tr('Sortiere Sender in eigene Ordner'),
    ),
    tile(
      MediaKind.movie,
      Icons.movie_rounded,
      tr('Film-Ordner'),
      tr('Sortiere Filme in eigene Ordner'),
    ),
    tile(
      MediaKind.series,
      Icons.tv_rounded,
      tr('Serien-Ordner'),
      tr('Sortiere Serien in eigene Ordner'),
    ),
    _Tile(
      icon: Icons.file_download_rounded,
      title: tr('In Datei sichern'),
      subtitle: tr('Favoriten und Ordner als Datei speichern'),
      onPressed: () async {
        final message = await ref.saveBackup(await ref.createBackup());
        if (message != null && context.mounted) _say(context, message);
      },
    ),
    _Tile(
      icon: Icons.file_upload_rounded,
      title: tr('Aus Datei einspielen'),
      subtitle: ref.watch(backupDialogsProvider) == null
          ? tr('Die zuletzt gesicherte Datei laden')
          : tr('Eine Sicherungsdatei auswählen'),
      onPressed: () async {
        final backup = await ref.loadBackup();
        if (backup.cancelled || !context.mounted) return;
        await _restore(
          context,
          ref,
          () async => backup.text,
          tr('Keine Sicherung gefunden.'),
        );
      },
    ),
    _Tile(
      icon: Icons.content_copy_rounded,
      title: tr('In Zwischenablage kopieren'),
      subtitle: tr('Andere Geräte im WLAN können sie 10 Minuten lang holen'),
      onPressed: () async {
        final text = await ref.createBackup();
        await ref.read(clipboardProvider).write(text);
        var shared = true;
        try {
          await ref.read(favoritesLanProvider).share(text);
        } on Object {
          shared = false;
        }
        if (!context.mounted) return;
        if (FavoritesBackup.parse(text)?.isEmpty ?? false) {
          return _say(
            context,
            tr('Dieses Profil hat noch keine Favoriten und Ordner.'),
          );
        }
        _say(
          context,
          shared
              ? tr(
                  'Kopiert. Tippe jetzt auf den anderen Geräten auf „Aus Zwischenablage einspielen“.',
                )
              : tr('Kopiert, aber die Freigabe im WLAN ist nicht möglich.'),
        );
      },
    ),
    _Tile(
      icon: Icons.content_paste_rounded,
      title: tr('Aus Zwischenablage einspielen'),
      subtitle: tr('Von einem anderen Gerät im WLAN oder diesem'),
      onPressed: () {
        _say(context, tr('Suche im WLAN …'));
        unawaited(
          _restore(
            context,
            ref,
            () async =>
                await ref.read(favoritesLanProvider).fetch() ??
                await ref.read(clipboardProvider).read(),
            tr('Kein Gerät im WLAN gefunden, die Zwischenablage ist leer.'),
          ),
        );
      },
    ),
  ];
}

List<Widget> _downloads(BuildContext context, WidgetRef ref) {
  final folder = ref.watch(downloadFolderLabelProvider).value ?? '…';
  final onNas = (ref.watch(nasDownloadTargetProvider).value?.serverId ?? 0) > 0;
  final shares = ref.watch(nasLibraryFoldersProvider);
  final connections = ref.watch(downloadConnectionsProvider).value ?? 3;
  Future<void> show(Future<String?> action) async {
    final message = await action;
    if (message != null && context.mounted) _say(context, message);
  }

  return [
    _Tile(
      icon: Icons.folder_open_rounded,
      title: tr('Download-Ziel'),
      subtitle: folder,
      onPressed: () => unawaited(show(chooseDownloadFolder(context, ref))),
    ),
    if (onNas) ...[
      _Tile(
        icon: Icons.speed_rounded,
        title: tr('Verbindungen pro NAS-Download'),
        subtitle: connections == 1
            ? tr('1 Verbindung')
            : tr('{0} Verbindungen, schneller, wenn der Anbieter es zulässt', [
                connections,
              ]),
        // Jedes Antippen eine mehr, nach vier wieder eine.
        onPressed: () => unawaited(
          ref
              .read(downloadConnectionsProvider.notifier)
              .set(connections % 4 + 1),
        ),
      ),
      _Tile(
        icon: Icons.movie_outlined,
        title: tr('Ordner für Filme'),
        subtitle: tr('Auf dem NAS ändern'),
        onPressed: () =>
            unawaited(show(changeNasFolder(context, ref, series: false))),
      ),
      _Tile(
        icon: Icons.tv_rounded,
        title: tr('Ordner für Serien'),
        subtitle: tr(
          'Auf dem NAS ändern, jede Serie bekommt einen Unterordner',
        ),
        onPressed: () =>
            unawaited(show(changeNasFolder(context, ref, series: true))),
      ),
    ],
    _Tile(
      icon: Icons.image_search_rounded,
      title: tr('Cover aus dem Internet'),
      subtitle: (ref.watch(hasTmdbKeyProvider).value ?? false)
          ? tr('Filme und Serien über TMDB, Serien auch über TVmaze')
          : tr('Serien automatisch. Für Filme einen TMDB-Schlüssel eintragen'),
      onPressed: () => unawaited(show(editCoverKey(context, ref))),
    ),
    _Tile(
      icon: Icons.download_rounded,
      title: 'Downloads',
      subtitle: tr('Geladene Filme und Folgen ansehen'),
      onPressed: () => openDownloads(context),
    ),
    _Tile(
      icon: Icons.video_file_rounded,
      title: tr('Aufnahme-Ziel'),
      subtitle: ref.watch(recordingFolderLabelProvider).value ?? '…',
      onPressed: () => unawaited(show(chooseRecordingFolder(context, ref))),
    ),
    if ((ref.watch(nasRecordTargetProvider).value?.serverId ?? 0) > 0)
      _Tile(
        icon: Icons.folder_special_rounded,
        title: tr('Ordner für Aufnahmen'),
        subtitle: tr('Auf dem NAS ändern'),
        onPressed: () => unawaited(show(changeNasRecordFolder(context, ref))),
      ),
    _Tile(
      icon: Icons.fiber_manual_record_rounded,
      title: tr('Aufnahmen'),
      subtitle: tr('Geplante und fertige Aufnahmen, solange die App läuft'),
      onPressed: () => openRecordings(context),
    ),
    _Tile(
      icon: Icons.video_collection_rounded,
      title: tr('Kachel „Meine Videos“ auf der Startseite'),
      subtitle: tr('Zeigt die eigenen Videos aus Ordnern auf dem NAS'),
      switchValue:
          shares.isNotEmpty &&
          (ref.watch(nasLibraryProvider).value?.visible ?? false),
      onPressed: () => unawaited(show(toggleNasLibrary(context, ref))),
    ),
    for (final entry in shares)
      _Tile(
        icon: Icons.folder_shared_rounded,
        title: tr('Videoordner: {0}', [nasFolderLabel(entry, shares)]),
        subtitle: 'NAS „${entry.$2.name}“ · ${entry.$1.path}',
        onPressed: () =>
            unawaited(editNasLibraryFolder(context, ref, entry.$1)),
      ),
    _Tile(
      icon: Icons.create_new_folder_rounded,
      title: tr('Videoordner hinzufügen'),
      subtitle: tr('Zum Umbenennen oder Entfernen einen Ordner oben antippen'),
      onPressed: () => unawaited(show(addNasLibraryFolder(context, ref))),
    ),
    _Tile(
      icon: Icons.dns_rounded,
      title: tr('NAS öffnen'),
      subtitle: tr('Videos von einer SMB-Freigabe im Heimnetz abspielen'),
      onPressed: () => openNas(context),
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
      title: tr('PIN entfernen?'),
      message: tr('Alle gesperrten Kategorien sind danach frei zugänglich.'),
      action: tr('Entfernen'),
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(pinRepositoryProvider).remove();
    if (context.mounted) ref.invalidate(hasPinProvider);
  }

  return [
    _Tile(
      icon: Icons.category_outlined,
      title: tr('Kategorien verwalten'),
      subtitle: tr(
        'Ausblenden oder mit PIN sperren: Live-TV, Filme und Serien',
      ),
      onPressed: () => openCategories(context),
    ),
    _Tile(
      icon: Icons.pin_outlined,
      title: hasPin ? tr('PIN ändern') : tr('PIN festlegen'),
      subtitle: tr('Schützt gesperrte Kategorien'),
      onPressed: changePin,
    ),
    if (hasPin)
      _Tile(
        icon: Icons.lock_open_rounded,
        title: tr('PIN entfernen'),
        danger: true,
        onPressed: removePin,
      ),
  ];
}

List<Widget> _info(BuildContext context) => [
  _Tile(
    icon: Icons.system_update_rounded,
    title: tr('Nach Updates suchen'),
    subtitle: tr('Neue Versionen von GitHub laden und installieren'),
    onPressed: () => checkForUpdate(context),
  ),
  _Tile(
    icon: Icons.info_outline_rounded,
    title: tr('Über {0}', [AppInfo.name]),
    subtitle: AppInfo.copyright,
    onPressed: () => openAbout(context),
  ),
];
