import '../vod/episode_title.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_chip.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../core/widgets/progress_mark.dart';
import '../../core/widgets/text_dialog.dart';
import '../../core/widgets/network_picture.dart';
import '../../data/download/download_manager.dart';
import '../../data/download/nfo.dart';
import '../../data/nas/iso_dvd.dart';
import '../../data/nas/nas_client.dart';
import '../../data/nas/nas_server.dart';
import '../../data/providers.dart';
import '../../data/recording/recording_manager.dart';
import '../downloads/download_folder.dart';
import '../downloads/download_providers.dart';
import '../player/playback.dart';
import '../player/resume_dialog.dart';
import '../recordings/recording_providers.dart';
import '../vod/poster_card.dart' show PosterFallback;
import 'nas_cover.dart';
import 'nas_dvd.dart';
import 'nas_folder_dialog.dart';
import 'nas_positions.dart';
import 'nas_progress_sync.dart';
import 'nas_providers.dart';
import '../../data/nas/smb_nas_client.dart' show nasErrorText;
import '../../core/widgets/marquee_text.dart';

const _key = 'nas.library';

/// Ein Ordner auf einem NAS mit eigenen Videos.
class NasFolder {
  const NasFolder({required this.serverId, required this.path, this.title});

  final int serverId;
  final String path;

  /// Selbst vergebener Name, sonst `null`.
  final String? title;

  /// Der vergebene Name, sonst der Name des Ordners.
  String get name =>
      title ?? path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? '/';

  NasFolder renamed(String text) => NasFolder(
    serverId: serverId,
    path: path,
    title: text.trim().isEmpty ? null : text.trim(),
  );

  @override
  bool operator ==(Object other) =>
      other is NasFolder && other.serverId == serverId && other.path == path;

  @override
  int get hashCode => Object.hash(serverId, path);

  Map<String, Object?> toJson() => {
    'serverId': serverId,
    'folder': path,
    'name': ?title,
  };

  static NasFolder? fromJson(Object? json) {
    if (json is! Map) return null;
    final serverId = json['serverId'];
    final folder = json['folder'];
    final name = json['name'];
    if (serverId is! int || folder is! String) return null;
    return NasFolder(
      serverId: serverId,
      path: folder,
      title: name is String && name.isNotEmpty ? name : null,
    );
  }
}

/// Die eigenen Videos: ein oder mehrere Ordner.
class NasLibrary {
  const NasLibrary({this.folders = const [], this.visible = false});

  final List<NasFolder> folders;

  /// Ob die Startseite dafür eine Kachel zeigt. Aus, bis man sie einschaltet.
  final bool visible;

  NasLibrary copyWith({List<NasFolder>? folders, bool? visible}) => NasLibrary(
    folders: folders ?? this.folders,
    visible: visible ?? this.visible,
  );

  Map<String, Object?> toJson() => {
    'folders': [for (final f in folders) f.toJson()],
    'visible': visible,
  };

  static NasLibrary fromJson(Object? json) {
    if (json is! Map) return const NasLibrary();
    final list = json['folders'];
    return NasLibrary(
      folders: [
        if (list is List)
          for (final item in list) ?NasFolder.fromJson(item)
        else
          // Die erste Fassung kannte nur einen Ordner.
          ?NasFolder.fromJson(json),
      ],
      visible: json['visible'] == true,
    );
  }
}

final nasLibraryProvider =
    AsyncNotifierProvider<NasLibraryController, NasLibrary>(
      NasLibraryController.new,
    );

class NasLibraryController extends AsyncNotifier<NasLibrary> {
  @override
  Future<NasLibrary> build() async {
    final text = (await ref.watch(settingsRepositoryProvider).readAll())[_key];
    if (text == null) return const NasLibrary();
    try {
      return NasLibrary.fromJson(jsonDecode(text));
    } on FormatException {
      return const NasLibrary();
    }
  }

  Future<void> set(NasLibrary library) async {
    await ref
        .read(settingsRepositoryProvider)
        .write(_key, jsonEncode(library.toJson()));
    state = AsyncData(library);
  }
}

/// Ordner samt Server. Ordner gelöschter Server fehlen.
final nasLibraryFoldersProvider = Provider<List<(NasFolder, NasServer)>>((ref) {
  final library = ref.watch(nasLibraryProvider).value ?? const NasLibrary();
  final servers = ref.watch(nasServersProvider).value ?? const [];
  return [
    for (final folder in library.folders)
      if (servers.where((s) => s.id == folder.serverId).firstOrNull
          case final server?)
        (folder, server),
  ];
});

/// Ob eines der NAS der Videothek gerade antwortet. Solange nicht, gibt es auf
/// der Startseite keine Kachel „Meine Videos“. Geprüft wird beim Öffnen, dann
/// regelmäßig und wenn die App wieder nach vorn kommt.
final nasReachableProvider = NotifierProvider.autoDispose<NasReachable, bool>(
  NasReachable.new,
);

class NasReachable extends Notifier<bool> {
  static const interval = Duration(seconds: 15);

  bool _checking = false;
  List<int> _servers = const [];

  @override
  bool build() {
    final ids = ref.watch(
      nasLibraryFoldersProvider.select(
        (folders) => {for (final (_, server) in folders) server.id}.join(','),
      ),
    );
    _servers = [
      for (final id in ids.split(','))
        if (id.isNotEmpty) int.parse(id),
    ];
    final timer = Timer.periodic(interval, (_) => unawaited(_check()));
    final lifecycle = AppLifecycleListener(onResume: () => unawaited(_check()));
    ref.onDispose(() {
      timer.cancel();
      lifecycle.dispose();
    });
    _checking = false;
    unawaited(Future.microtask(_check));
    return false;
  }

  Future<void> _check() async {
    if (_checking || !ref.mounted) return;
    _checking = true;
    final connections = ref.read(nasConnectionsProvider);
    var reachable = false;
    for (final id in _servers) {
      try {
        final client = await connections.clientFor(id);
        // Die Wurzel fragt den Server selbst, nichts Zwischengespeichertes.
        await client.list('/').timeout(const Duration(seconds: 20));
        reachable = true;
        break;
      } on Object {
        // Beim nächsten Mal neu verbinden.
        if (!ref.mounted) return;
        connections.forget(id);
      }
    }
    if (!ref.mounted) return;
    _checking = false;
    state = reachable;
  }
}

/// Beschriftung eines Ordners. Ohne eigenen Namen und bei zwei gleich
/// benannten Ordnern steht der Server davor.
String nasFolderLabel(
  (NasFolder, NasServer) entry,
  List<(NasFolder, NasServer)> all,
) {
  final (folder, server) = entry;
  final twice = all.where((e) => e.$1.name == folder.name).length > 1;
  return folder.title == null && twice
      ? '${server.name} · ${folder.name}'
      : folder.name;
}

/// Fragt nach dem Namen für die Auswahl. Leer heißt Ordnername, `null`
/// abgebrochen.
Future<String?> _askName(BuildContext context, NasFolder folder) => askText(
  context,
  title: tr('Name für den Ordner'),
  label: tr('Name (optional)'),
  icon: Icons.label_outline_rounded,
  action: tr('Speichern'),
  initial: folder.title ?? '',
  hint: folder.renamed('').name,
);

/// Wählt ein NAS und einen Ordner und nimmt ihn dazu. Gibt eine Meldung
/// zurück oder `null`.
Future<String?> addNasLibraryFolder(BuildContext context, WidgetRef ref) async {
  final servers = await ref.read(nasServersProvider.future);
  if (servers.isEmpty) {
    return tr('Lege zuerst unter „NAS öffnen“ einen Server an.');
  }
  await ref.read(nasLibraryProvider.future);
  if (!context.mounted) return null;
  final id = servers.length == 1
      ? servers.single.id
      : await choose<int>(
          context,
          title: tr('Welches NAS?'),
          selected: servers.first.id,
          options: {for (final s in servers) s.id: s.name},
        );
  if (id == null || !context.mounted) return null;
  final path = await pickNasFolder(
    context,
    servers.firstWhere((s) => s.id == id),
  );
  if (path == null) return null;
  final library = await ref.read(nasLibraryProvider.future);
  final folder = NasFolder(serverId: id, path: path);
  if (library.folders.contains(folder)) {
    return tr('Diesen Ordner gibt es schon.');
  }
  if (!context.mounted) return null;
  // Auch ohne Namen, auch bei Abbruch, ist der Ordner gewählt.
  final name = await _askName(context, folder) ?? '';
  await ref
      .read(nasLibraryProvider.notifier)
      .set(
        library.copyWith(folders: [...library.folders, folder.renamed(name)]),
      );
  return tr('Ordner für eigene Videos: {0}', [path]);
}

enum _Change { rename, remove }

/// Ein Ordner aus den Einstellungen: umbenennen oder entfernen.
Future<void> editNasLibraryFolder(
  BuildContext context,
  WidgetRef ref,
  NasFolder folder,
) async {
  final change = await choose<_Change>(
    context,
    title: folder.name,
    selected: _Change.rename,
    options: {
      _Change.rename: tr('Umbenennen'),
      _Change.remove: tr('Entfernen'),
    },
  );
  if (change == null || !context.mounted) return;
  if (change == _Change.remove) {
    return removeNasLibraryFolder(context, ref, folder);
  }
  final name = await _askName(context, folder);
  if (name == null) return;
  final library = await ref.read(nasLibraryProvider.future);
  await ref
      .read(nasLibraryProvider.notifier)
      .set(
        library.copyWith(
          folders: [
            for (final f in library.folders)
              if (f == folder) f.renamed(name) else f,
          ],
        ),
      );
}

/// Nimmt den Ordner nach Rückfrage aus den eigenen Videos. Auf dem NAS bleibt
/// alles, wie es ist.
Future<void> removeNasLibraryFolder(
  BuildContext context,
  WidgetRef ref,
  NasFolder folder,
) async {
  final sure = await confirm(
    context,
    title: tr('„{0}“ entfernen?', [folder.name]),
    message: tr(
      'Der Ordner erscheint nicht mehr bei „Meine Videos“. Die Dateien auf dem NAS bleiben.',
    ),
    action: tr('Entfernen'),
  );
  if (!sure) return;
  final library = await ref.read(nasLibraryProvider.future);
  await ref
      .read(nasLibraryProvider.notifier)
      .set(
        library.copyWith(
          folders: [
            for (final f in library.folders)
              if (f != folder) f,
          ],
        ),
      );
}

/// Schaltet die Kachel auf der Startseite ein oder aus. Ohne Ordner wird
/// zuerst einer gewählt. Gibt eine Meldung zurück oder `null`.
Future<String?> toggleNasLibrary(BuildContext context, WidgetRef ref) async {
  var library = await ref.read(nasLibraryProvider.future);
  if (ref.read(nasLibraryFoldersProvider).isEmpty) {
    if (!context.mounted) return null;
    final message = await addNasLibraryFolder(context, ref);
    library = await ref.read(nasLibraryProvider.future);
    // Abgebrochen oder noch kein NAS: Der Schalter bleibt aus.
    if (ref.read(nasLibraryFoldersProvider).isEmpty) return message;
    // Ein neuer erster Ordner heißt: einschalten.
    library = library.copyWith(visible: false);
  }
  await ref
      .read(nasLibraryProvider.notifier)
      .set(library.copyWith(visible: !library.visible));
  return null;
}

/// Titel aus einem Dateinamen, so wie ihn die Cover-Suche versteht:
/// "Der.Film.2019.1080p.BluRay.mkv" wird "Der Film (2019)".
String libraryTitle(String fileName, {bool folder = false}) {
  // Ordner haben keine Endung, ihr Name bleibt ganz.
  var name = folder
      ? fileName
      : fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,4}$'), '');
  // Ohne Leerzeichen dienen Punkte und Unterstriche als Ersatz dafür.
  if (!name.contains(' ')) name = name.replaceAll(RegExp(r'[._]+'), ' ');
  final year = RegExp(r'[ \(\[]((?:19|20)\d{2})(?=[ \)\]]|$)').firstMatch(name);
  if (year != null && year.start > 0) {
    return '${name.substring(0, year.start).trim()} (${year[1]})';
  }
  final tag = RegExp(
    r' (?:2160p|1080p|720p|480p|4k|uhd|bluray|bdrip|brrip|web-?dl|webrip|hdtv|dvdrip|x26[45]|hevc|german|multi)\b',
    caseSensitive: false,
  ).firstMatch(name);
  return (tag == null ? name : name.substring(0, tag.start)).trim();
}

/// Titel zum Anzeigen. [libraryTitle] endet hinter der Jahreszahl, bei Folgen
/// ginge so Nummer und Name verloren: Aus
/// "Serie (2006) - S01E03 - Titel [123].mkv" wird "S1 F3 · Titel". Außerhalb
/// eines Staffelordners steht der Name der Serie davor.
String videoLabel(String path) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  final fileName = parts.isEmpty ? path : parts.last;
  final name = fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,4}$'), '');
  final episode = RegExp(
    r'(?<![A-Za-z0-9])s(\d{1,3})\s*[efx](\d{1,4})(?!\d)',
    caseSensitive: false,
  ).firstMatch(name);
  if (episode == null) return libraryTitle(fileName);
  final number = int.parse(episode[2]!);
  var rest = name
      .substring(episode.end)
      // Die Nummer, die beim Herunterladen angehängt wird.
      .replaceFirst(RegExp(r'\s*\[\d+\]\s*$'), '');
  if (!rest.contains(' ')) rest = rest.replaceAll(RegExp(r'[._]+'), ' ');
  rest = rest.replaceFirst(RegExp(r'^[\s\-–—:.|_]+'), '');
  final tag = RegExp(
    r'(?:^| )(?:2160p|1080p|720p|480p|4k|uhd|bluray|bdrip|web-?dl|webrip|hdtv|x26[45]|hevc)\b',
    caseSensitive: false,
  ).firstMatch(rest);
  if (tag != null) rest = rest.substring(0, tag.start);
  final label = [
    episodeCode(int.parse(episode[1]!), number),
    if (rest.trim().isNotEmpty) rest.trim(),
  ].join(' · ');
  final inSeason =
      parts.length > 1 &&
      RegExp(
        r'^(staffel|season|specials)\b',
        caseSensitive: false,
      ).hasMatch(parts[parts.length - 2]);
  final series = libraryTitle(
    name.substring(0, episode.start),
    folder: true,
  ).replaceFirst(RegExp(r'[\s\-–—:|]+$'), '');
  return inSeason || series.isEmpty ? label : '$series · $label';
}

Future<void> openNasLibrary(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const NasLibraryScreen()),
);

/// Die eigenen Videos als Cover, Unterordner zuerst. Oben wählt man zwischen
/// den freigegebenen Ordnern. Downloads und Aufnahmen der App fehlen hier,
/// sie stehen unter „Downloads“.
/// Ob „Meine Videos“ als Liste statt als Kacheln erscheint. Bleibt gemerkt.
final nasListViewProvider = AsyncNotifierProvider<NasListView, bool>(
  NasListView.new,
);

class NasListView extends AsyncNotifier<bool> {
  static const _key = 'nas.view';

  @override
  Future<bool> build() async =>
      (await ref.watch(settingsRepositoryProvider).readAll())[_key] == 'list';

  Future<void> set(bool list) async {
    state = AsyncData(list);
    await ref
        .read(settingsRepositoryProvider)
        .write(_key, list ? 'list' : null);
  }
}

class NasLibraryScreen extends ConsumerStatefulWidget {
  const NasLibraryScreen({super.key, this.folder, this.root});

  /// Ein Unterordner. Ohne Angabe die gewählten Ordner mit Auswahl.
  final NasFolder? folder;

  /// Die Freigabe, in der [folder] liegt. Dort steht der abgeglichene Stand.
  final NasFolder? root;

  @override
  ConsumerState<NasLibraryScreen> createState() => _NasLibraryScreenState();
}

class _NasLibraryScreenState extends ConsumerState<NasLibraryScreen> {
  static const _titleHeight = 48.0;

  /// Höhe einer Zeile in der Listenansicht, das Bild ist zwei Drittel so breit
  /// wie hoch.
  static const _rowHeight = 96.0;

  NasFolder? _selected;
  NasFolder? _loaded;

  /// Mit mehreren Freigaben beginnt der Fokus oben auf der ersten.
  bool _chipsShown = false;
  Future<List<NasEntry>>? _entries;

  static String _plain(String path) => path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;

  Future<List<NasEntry>> _load(NasFolder folder) async {
    final id = folder.serverId;
    try {
      final client = await ref.read(nasConnectionsProvider).clientFor(id);
      final entries = await client.list(folder.path);
      final (folders, files) = await _ownFiles(id);
      return [
        for (final e in entries)
          if (e.isDirectory &&
              !isCoverFolder(e) &&
              !isDvdPart(e) &&
              !folders.contains(e.path))
            e,
        for (final e in entries)
          if (e.isVideo && !files.contains(e.path)) e,
      ];
    } on Object {
      // Beim nächsten Versuch neu verbinden.
      ref.read(nasConnectionsProvider).forget(id);
      rethrow;
    }
  }

  /// Was die App selbst auf diesem NAS ablegt: die Zielordner unterhalb der
  /// Videothek und einzelne Dateien.
  Future<(Set<String>, Set<String>)> _ownFiles(int serverId) async {
    final downloads = await ref.read(nasDownloadTargetProvider.future);
    final recordings = await ref.read(nasRecordTargetProvider.future);
    final folders = {
      if (downloads?.serverId == serverId) ...[
        _plain(downloads!.movieFolder),
        _plain(downloads.seriesFolder),
      ],
      if (recordings?.serverId == serverId) _plain(recordings!.folder),
    };
    final files = <String>{
      for (final e
          in ref.read(downloadManagerProvider)?.entries.value ??
              const <DownloadEntry>[])
        if (e.nasServerId == serverId) ?e.nasPath,
      for (final e
          in ref.read(recordingManagerProvider)?.entries.value ??
              const <Recording>[])
        if (e.nasServerId == serverId) ?e.nasPath,
    };
    return (folders, files);
  }

  /// Die Teile des Films, wenn [path] ein DVD-Ordner ist.
  Future<List<String>?> _dvdParts(NasFolder folder, String path) async {
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(folder.serverId);
      return await dvdMovie(await client.list(path), list: client.list);
    } on Object {
      // Der Ordner zeigt den Fehler beim Öffnen selbst an.
      return null;
    }
  }

  /// Die Stücke des Hauptfilms, wenn [path] eine DVD-ISO ist.
  Future<IsoDvdMovie?> _isoMovie(NasFolder folder, String path) async {
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(folder.serverId);
      Future<Uint8List> read(int start, int end) async {
        final out = BytesBuilder(copy: false);
        await client.read(path, start, end).forEach(out.add);
        return out.takeBytes();
      }

      return await isoDvdMovie(read);
    } on Object {
      // Ohne lesbares Abbild bleibt der Weg über die ganze Datei.
      return null;
    }
  }

  /// Liest eine Beschreibung vom NAS, `null`, wenn es keine gibt.
  Future<Nfo?> _nfo(int serverId, String path) async {
    try {
      final client = await ref.read(nasConnectionsProvider).clientFor(serverId);
      final size = await client.sizeOrNull(path);
      // Mehr als ein paar Kilobyte hat keine Beschreibung.
      if (size == null || size > 1 << 20) return null;
      final bytes = <int>[];
      await client.read(path, 0, size).forEach(bytes.addAll);
      return Nfo.parse(utf8.decode(bytes, allowMalformed: true));
    } on Object {
      return null;
    }
  }

  /// Bei einer Serie oder einer ihrer Staffeln: worum es geht.
  Future<Nfo?> _aboutShow(NasFolder folder) {
    final parts = folder.path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length > 1 &&
        RegExp(
          r'^(staffel|season|specials)\b',
          caseSensitive: false,
        ).hasMatch(parts.last)) {
      parts.removeLast();
    }
    return _nfo(folder.serverId, '/${parts.join('/')}/tvshow.nfo');
  }

  Future<Nfo?>? _show;

  /// `true`, wenn abgespielt werden soll.
  Future<bool> _showAbout(BuildContext context, String title, Nfo about) async {
    const muted = TextStyle(color: AppColors.textMuted);
    final facts = [
      ?about.released,
      ?about.genre,
      if (about.rating case final rating?) '★ ${rating.toStringAsFixed(1)}',
    ];
    final play = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (facts.isNotEmpty) Text(facts.join(' · '), style: muted),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        if (about.plot case final plot?) Text(plot),
                        if (about.cast case final cast?)
                          Text(tr('Mit: {0}', [cast]), style: muted),
                      ],
                    ),
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    AppButton(
                      label: tr('Abspielen'),
                      icon: Icons.play_arrow_rounded,
                      primary: true,
                      autofocus: true,
                      onPressed: () => Navigator.pop(context, true),
                    ),
                    AppButton(
                      label: tr('Abbrechen'),
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return play ?? false;
  }

  NasPositions _positions() => NasPositions(
    ref.read(settingsRepositoryProvider),
    profileId: ref.read(activeProfileProvider).value?.id ?? 0,
  );

  /// Gleicht den Fortschritt dieses Profils mit der Datei auf dem NAS ab, damit
  /// andere Geräte ihn sehen und er von dort hierher kommt.
  Future<void> _syncProgress(NasFolder root) async {
    final profile = ref.read(activeProfileProvider).value;
    if (profile == null) return;
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(root.serverId);
      final changed = await NasProgressSync(_positions()).sync(
        client,
        serverId: root.serverId,
        root: root.path,
        profile: profile.name,
      );
      if (changed && mounted) ref.invalidate(nasProgressProvider);
    } on Object {
      // Ohne NAS bleibt der Stand dieses Geräts.
    }
  }

  /// Zahlen zählen als Zahlen: "Folge 2" kommt vor "Folge 10".
  static int _natural(String a, String b) {
    final part = RegExp(r'\d+|\D+');
    final x = [for (final m in part.allMatches(a.toLowerCase())) m[0]!];
    final y = [for (final m in part.allMatches(b.toLowerCase())) m[0]!];
    for (var i = 0; i < x.length && i < y.length; i++) {
      final n = int.tryParse(x[i]);
      final m = int.tryParse(y[i]);
      final c = n != null && m != null ? n.compareTo(m) : x[i].compareTo(y[i]);
      if (c != 0) return c;
    }
    return x.length.compareTo(y.length);
  }

  /// Die Folge nach [entry] samt aller, die danach kommen: der Rest des
  /// Ordners, bei einer Staffel auch die nächsten Staffeln. `null`, wenn
  /// [entry] keine Folge einer Serie ist oder keine mehr kommt.
  Future<PlaybackRequest?> _followingEpisodes(
    NasFolder folder,
    NasEntry entry,
    NasPositions positions,
  ) async {
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(folder.serverId);
      List<String> videos(List<NasEntry> list) => [
        for (final e in list)
          if (e.isVideo) e.path,
      ]..sort((a, b) => _natural(a.split('/').last, b.split('/').last));
      final here = videos(await client.list(folder.path));
      final at = here.indexOf(entry.path);
      if (at < 0 || !isEpisodes([for (final p in here) p.split('/').last])) {
        return null;
      }
      final following = [...here.skip(at + 1)];
      // Eine Staffel führt in die nächste.
      final cut = folder.path.lastIndexOf('/');
      final parent = cut <= 0 ? '/' : folder.path.substring(0, cut);
      final parentName = parent
          .split('/')
          .where((p) => p.isNotEmpty)
          .lastOrNull;
      final own = folder.path.substring(cut + 1);
      if (parentName != null && isSeasonFolder(own, parentName)) {
        final seasons = [
          for (final e in await client.list(parent))
            if (e.isDirectory &&
                !isCoverFolder(e) &&
                isSeasonFolder(e.name, parentName))
              e,
        ]..sort((a, b) => _natural(a.name, b.name));
        final index = seasons.indexWhere((e) => e.path == folder.path);
        if (index >= 0) {
          for (final season in seasons.skip(index + 1).take(4)) {
            following.addAll(videos(await client.list(season.path)));
          }
        }
      }
      final proxy = ref.read(nasProxyProvider);
      final server = ref
          .read(nasServersProvider)
          .value
          ?.where((s) => s.id == folder.serverId)
          .firstOrNull
          ?.name;
      // Von hinten aufgebaut: Jede Folge kennt ihre nächste.
      PlaybackRequest? next;
      for (final path in following.take(80).toList().reversed) {
        final after = next;
        next = PlaybackRequest(
          uri: await proxy.urlFor(folder.serverId, path),
          title: videoLabel(path),
          subtitle: server,
          isLive: false,
          onProgress: positions.recorder('${folder.serverId}:$path'),
          next: after == null ? null : () => after,
        );
      }
      return next;
    } on Object {
      return null;
    }
  }

  Future<void> _open(NasFolder folder, NasEntry entry) async {
    // Eine DVD ist ein Film, kein Ordner zum Durchstöbern.
    final parts = entry.isDirectory
        ? await _dvdParts(folder, entry.path)
        : null;
    if (!mounted) return;
    if (entry.isDirectory && parts == null) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => NasLibraryScreen(
            folder: NasFolder(serverId: folder.serverId, path: entry.path),
            root: widget.root ?? folder,
          ),
        ),
      );
      return;
    }
    // Liegt eine Beschreibung daneben, kommt sie vor der Wiedergabe.
    if (parts == null) {
      final dot = entry.path.lastIndexOf('.');
      final about = await _nfo(
        folder.serverId,
        '${entry.path.substring(0, dot)}.nfo',
      );
      if (!mounted) return;
      if (about != null &&
          !await _showAbout(context, videoLabel(entry.path), about)) {
        return;
      }
      if (!mounted) return;
    }
    final proxy = ref.read(nasProxyProvider);
    // Eine DVD-ISO spielt nur ihren Hauptfilm, ohne Menü und mit richtiger Länge.
    final iso = parts == null && entry.name.toLowerCase().endsWith('.iso')
        ? await _isoMovie(folder, entry.path)
        : null;
    final url = parts != null
        ? await proxy.urlForParts(folder.serverId, parts)
        : iso != null
        ? await proxy.urlForSegments(
            folder.serverId,
            entry.path,
            iso.segments,
            audio: iso.audioLanguages,
          )
        : await proxy.urlFor(folder.serverId, entry.path);
    if (!mounted) return;
    // Angefangene Videos: fragen, wo es weitergehen soll.
    final positions = _positions();
    final id = '${folder.serverId}:${entry.path}';
    final saved = await positions.of(id);
    if (!mounted) return;
    final startAt = await askResume(context, saved);
    if (startAt == null || !mounted) return;
    final next = parts == null && !entry.isDirectory
        ? await _followingEpisodes(folder, entry, positions)
        : null;
    if (!mounted) return;
    await ref.read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: url,
        startAt: startAt,
        onProgress: positions.recorder(id),
        next: next == null ? null : () => next,
        title: entry.isDirectory
            ? libraryTitle(entry.name, folder: true)
            : videoLabel(entry.path),
        subtitle: ref
            .read(nasServersProvider)
            .value
            ?.where((s) => s.id == folder.serverId)
            .firstOrNull
            ?.name,
        isLive: false,
      ),
    );
    // Was gerade gesehen wurde, zeigt die Liste gleich an.
    await positions.flush();
    if (!mounted) return;
    ref.invalidate(nasProgressProvider);
    await _syncProgress(widget.root ?? folder);
  }

  /// Löscht den Ordner samt Inhalt auf dem NAS, nach Rückfrage.
  Future<void> _delete(NasFolder folder, NasEntry entry) async {
    final name = libraryTitle(entry.name, folder: true);
    final sure = await confirm(
      context,
      title: tr('„{0}“ löschen?', [name]),
      message: tr(
        'Der Ordner und alles darin wird auf dem NAS gelöscht. Das lässt sich nicht rückgängig machen.',
      ),
      action: tr('Löschen'),
    );
    if (!sure || !mounted) return;
    String? error;
    try {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(folder.serverId);
      await deleteFolderTree(client, entry.path);
    } on Object catch (e) {
      ref.read(nasConnectionsProvider).forget(folder.serverId);
      error = nasErrorText(e);
    }
    if (!mounted) return;
    ref.invalidate(nasProgressProvider);
    final reload = _load(folder);
    setState(() {
      _entries = reload;
    });
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(error))),
      );
    }
  }

  Widget _grid(NasFolder folder) => FutureBuilder(
    // Je Ordner ein eigener Aufbau, sonst stünde kurz noch der vorige da.
    key: ValueKey(folder),
    future: _entries,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return MessageView(
          tr(nasErrorText(snapshot.error!)),
          icon: Icons.error_outline_rounded,
          onRetry: () {
            final reload = _load(folder);
            setState(() {
              _entries = reload;
            });
          },
        );
      }
      final entries = snapshot.data;
      if (entries == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (entries.isEmpty) {
        return MessageView(
          tr('Hier liegen keine Ordner oder Videos.'),
          icon: Icons.folder_off_rounded,
        );
      }
      if (ref.watch(nasListViewProvider).value ?? false) {
        return ListView.builder(
          padding: const EdgeInsets.all(8),
          itemExtent: _rowHeight,
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _Tile(
                entry,
                serverId: folder.serverId,
                width: (_rowHeight - 14) / 1.5,
                autofocus: index == 0 && !_chipsShown,
                list: true,
                onTap: () => unawaited(_open(folder, entry)),
                onDelete: entry.isDirectory
                    ? () => unawaited(_delete(folder, entry))
                    : null,
              ),
            );
          },
        );
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          const gap = 12.0;
          const padding = 8.0;
          final width = constraints.maxWidth - 2 * padding;
          final columns = (width / 150).ceil().clamp(2, 12);
          final itemWidth = (width - (columns - 1) * gap) / columns;
          return GridView.builder(
            padding: const EdgeInsets.all(padding),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: itemWidth * 1.5 + _titleHeight,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _Tile(
                entry,
                serverId: folder.serverId,
                width: itemWidth,
                autofocus: index == 0 && !_chipsShown,
                onTap: () => unawaited(_open(folder, entry)),
                onDelete: entry.isDirectory
                    ? () => unawaited(_delete(folder, entry))
                    : null,
              );
            },
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final sub = widget.folder;
    final shares = sub == null
        ? ref.watch(nasLibraryFoldersProvider)
        : const <(NasFolder, NasServer)>[];
    // Ein entfernter Ordner bleibt nicht ausgewählt.
    final folder =
        sub ??
        (shares.any((e) => e.$1 == _selected)
            ? _selected
            : shares.firstOrNull?.$1);
    if (folder != null && folder != _loaded) {
      _loaded = folder;
      _entries = _load(folder);
      unawaited(_syncProgress(widget.root ?? folder));
    }
    final list = ref.watch(nasListViewProvider).value ?? false;
    _chipsShown = shares.length > 1;
    return AppPage(
      title: sub == null ? tr('Meine Videos') : sub.name,
      trailing: AppIconButton(
        icon: list ? Icons.grid_view_rounded : Icons.view_list_rounded,
        label: list ? tr('Als Kacheln anzeigen') : tr('Als Liste anzeigen'),
        bordered: true,
        onPressed: () =>
            unawaited(ref.read(nasListViewProvider.notifier).set(!list)),
      ),
      child: folder == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.folder != null)
                  FutureBuilder<Nfo?>(
                    future: _show ??= _aboutShow(folder),
                    builder: (context, snapshot) {
                      final plot = snapshot.data?.plot;
                      return plot == null
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                              child: Text(
                                plot,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                ),
                              ),
                            );
                    },
                  ),
                if (shares.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in shares)
                          AppChip(
                            autofocus: entry == shares.first,
                            label: nasFolderLabel(entry, shares),
                            icon: Icons.folder_rounded,
                            selected: entry.$1 == folder,
                            onPressed: () =>
                                setState(() => _selected = entry.$1),
                          ),
                      ],
                    ),
                  ),
                Expanded(child: _grid(folder)),
              ],
            ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile(
    this.entry, {
    required this.serverId,
    required this.width,
    required this.autofocus,
    required this.onTap,
    this.onDelete,
    this.list = false,
  });

  /// Zeile mit kleinem Bild statt Kachel.
  final bool list;
  final NasEntry entry;
  final int serverId;
  final double width;
  final bool autofocus;
  final VoidCallback onTap;

  /// Löschen-Knopf an Ordnern, `null` ohne.
  final VoidCallback? onDelete;

  /// Das Bild aus dem Ordner auf dem NAS, sonst eines aus dem Internet.
  Widget _picture(WidgetRef ref, String title, double height) {
    final at = (serverId: serverId, path: entry.path);
    NasKind? kind = NasKind.movie;
    String? image;
    if (entry.isDirectory) {
      final found = ref.watch(nasFolderCoverProvider(at)).value;
      image = found?.image;
      kind = found?.kind;
    } else {
      image = ref.watch(nasVideoCoverProvider(at)).value;
    }
    Widget network(String? url, Widget fallback) => url == null
        ? fallback
        : NetworkPicture(url, width: width, height: height, fallback: fallback);
    final Widget empty = entry.isDirectory
        ? const ColoredBox(
            color: AppColors.surfaceHigh,
            child: Icon(
              Icons.folder_rounded,
              size: 56,
              color: AppColors.violet,
            ),
          )
        : const PosterFallback();
    String? search({required bool series}) =>
        ref.watch(coverProvider((title: title, series: series))).value;
    // Sammelordner werden nicht gesucht. Serien findet die App auch ohne
    // Schlüssel für Filme.
    final online = switch (kind) {
      null => null,
      NasKind.movie => search(series: false),
      NasKind.series => search(series: true),
    };
    final fallback = network(online, empty);
    return image == null
        ? fallback
        : network(
            ref
                .watch(nasImageUrlProvider((serverId: serverId, path: image)))
                .value,
            fallback,
          );
  }

  /// Gesehen (Häkchen) oder wie weit (Prozent), `null` bei noch nicht
  /// Angefangenem. Ordner zählen ihre gesehenen Videos.
  Widget? _mark(WidgetRef ref) {
    final all = ref.watch(nasProgressProvider).value ?? const {};
    final own = all['$serverId:${entry.path}'];
    var watched = own?.watched ?? false;
    var percent = own?.percent;
    if (own == null && entry.isDirectory) {
      final folder = ref
          .watch(
            nasFolderProgressProvider((serverId: serverId, path: entry.path)),
          )
          .value;
      if (folder != null) {
        watched = folder.watched >= folder.total;
        final share = (folder.watched * 100 / folder.total).round();
        percent = share > 0 ? share.clamp(1, 99) : null;
      }
    }
    return ProgressMark.of(watched: watched, percent: percent);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = _card(ref);
    final delete = onDelete;
    if (delete == null) return card;
    final title = libraryTitle(entry.name, folder: true);
    return Stack(
      children: [
        Positioned.fill(child: card),
        Positioned(
          right: list ? 40 : 2,
          bottom: list ? 0 : 2,
          top: list ? 0 : null,
          child: Center(
            widthFactor: 1,
            child: AppIconButton(
              icon: Icons.delete_outline_rounded,
              label: tr('{0} löschen', [title]),
              onPressed: delete,
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(WidgetRef ref) {
    final title = entry.isDirectory
        ? libraryTitle(entry.name, folder: true)
        : libraryTitle(entry.name);
    final picture = _picture(ref, title, width * 1.5);
    final mark = _mark(ref);
    // Die Cover-Suche braucht den Titel, die Anzeige auch Nummer und Name.
    final label = entry.isDirectory ? title : videoLabel(entry.path);
    const radius = BorderRadius.all(Radius.circular(12));
    if (list) {
      return FocusCard(
        autofocus: autofocus,
        focusedScale: 1.01,
        borderRadius: radius,
        onTap: onTap,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              child: SizedBox(
                width: width,
                height: double.infinity,
                child: picture,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: MarqueeText(
                label,
                maxLines: 2,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ?mark,
            if (onDelete != null) const SizedBox(width: 44),
            if (entry.isDirectory)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                ),
              )
            else if (mark != null)
              const SizedBox(width: 12),
          ],
        ),
      );
    }
    return FocusCard(
      autofocus: autofocus,
      borderRadius: radius,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  picture,
                  if (mark != null) Positioned(top: 6, right: 6, child: mark),
                ],
              ),
            ),
            SizedBox(
              height: _NasLibraryScreenState._titleHeight,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 8,
                  right: onDelete == null ? 8 : 48,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: MarqueeText(
                    label,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
