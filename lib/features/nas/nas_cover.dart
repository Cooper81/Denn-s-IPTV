// Cover, die neben den eigenen Videos auf dem NAS liegen.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/nas/nas_client.dart';
import 'nas_dvd.dart';
import 'nas_positions.dart';
import 'nas_providers.dart';

const _imageTypes = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};

/// Unterordner, in denen Sammlungen ihre Bilder ablegen.
const _coverFolders = {'cover', 'covers', 'artwork'};

/// Bilder mit diesen Wörtern sind Rückseiten, Scheiben oder Hintergründe.
final _notFront = RegExp(r'back|rück|\bcd\b|disc|fanart|backdrop|banner');

/// Namen, die ein Cover meist trägt.
final _front = RegExp(r'front|poster|cover|folder|vorne');

bool isImage(NasEntry entry) =>
    !entry.isDirectory &&
    _imageTypes.contains(entry.name.split('.').last.toLowerCase());

bool isCoverFolder(NasEntry entry) =>
    entry.isDirectory && _coverFolders.contains(entry.name.toLowerCase());

String _base(String name) =>
    name.replaceFirst(RegExp(r'\.[^.]+$'), '').toLowerCase();

/// Das Bild, das zum Video [video] heißt, etwa "Film.jpg" oder
/// "Film-poster.jpg".
NasEntry? _named(List<NasEntry> images, String? video) {
  if (video == null) return null;
  final base = _base(video);
  final wanted = {
    base,
    '$base-poster',
    '$base.poster',
    '$base-cover',
    '$base-thumb',
  };
  return images.where((e) => wanted.contains(_base(e.name))).firstOrNull;
}

/// Das wahrscheinlichste Cover unter [images].
NasEntry? _best(List<NasEntry> images) {
  final fronts = [
    for (final e in images)
      if (!_notFront.hasMatch(e.name.toLowerCase())) e,
  ];
  return fronts
          .where((e) => _front.hasMatch(e.name.toLowerCase()))
          .firstOrNull ??
      fronts.firstOrNull;
}

/// Pfad des Covers zum Ordner mit dem Inhalt [entries], oder zum Video
/// [video] darin. Liegen mehrere Videos im Ordner, zählt für ein einzelnes
/// nur ein Bild mit seinem Namen.
Future<String?> findNasCover(
  List<NasEntry> entries, {
  required Future<List<NasEntry>> Function(String path) list,
  String? video,
}) async {
  final videos = [
    for (final e in entries)
      if (e.isVideo) e,
  ];
  // Ein Ordner mit genau einem Film gehört ganz diesem Film.
  final name = video ?? (videos.length == 1 ? videos.single.name : null);
  final shared = video != null && videos.length > 1;
  final images = [
    for (final e in entries)
      if (isImage(e)) e,
  ];
  final direct = _named(images, name) ?? (shared ? null : _best(images));
  if (direct != null) return direct.path;

  final folder = entries.where(isCoverFolder).firstOrNull;
  if (folder == null) return null;
  final inside = [
    for (final e in await list(folder.path))
      if (isImage(e)) e,
  ];
  return (_named(inside, name) ?? (shared ? null : _best(inside)))?.path;
}

typedef NasPath = ({int serverId, String path});

/// Inhalt eines Ordners, einmal je Sitzung gelesen.
final _listingProvider = FutureProvider.autoDispose
    .family<List<NasEntry>, NasPath>((ref, at) async {
      final client = await ref
          .read(nasConnectionsProvider)
          .clientFor(at.serverId);
      final entries = await client.list(at.path);
      // Nur was geklappt hat, bleibt gemerkt.
      ref.keepAlive();
      return entries;
    });

Future<List<NasEntry>> _list(Ref ref, int serverId, String path) =>
    ref.watch(_listingProvider((serverId: serverId, path: path)).future);

/// Ob der Unterordner [name] eine Staffel oder ein Teil von [parent] ist, wie
/// "Staffel 2", "S01" oder "Michel 3". Eine Sammlung wie "Kinderserien" hat
/// stattdessen Unterordner mit ganz anderen Namen.
bool isSeasonFolder(String name, String parent) {
  final lower = name.toLowerCase();
  return RegExp(
        r'(staffel|season|disc|dvd|teil|volume|vol\.?)[ ._-]*\d+|^s\d{1,2}$|^\d{1,2}$',
      ).hasMatch(lower) ||
      lower.startsWith(parent.toLowerCase());
}

/// Wonach im Internet gesucht wird, wenn im Ordner selbst kein Bild liegt.
enum NasKind { movie, series }

/// Ob die Videodateien [names] Folgen einer Serie sind. Zwei oder drei
/// Dateien ohne Folgennummer sind meist ein geteilter Film (CD1, CD2).
bool isEpisodes(List<String> names) {
  if (names.length < 2) return false;
  if (names.length > 3) return true;
  final episode = RegExp(
    r's\d{1,2}\s*e\d{1,3}|\b\d{1,2}x\d{2}\b|folge|episode|^\d{1,3}[ ._-]',
    caseSensitive: false,
  );
  return names.any(episode.hasMatch);
}

/// Cover eines Ordners und was er enthält. `null` als Art heißt: eine
/// Sammlung, dafür gibt es kein Cover aus dem Internet.
Future<({String? image, NasKind? kind})> describeNasFolder(
  String path, {
  required Future<List<NasEntry>> Function(String path) list,
}) async {
  final entries = await list(path);
  var image = await findNasCover(entries, list: list);
  if (isDvd(entries)) return (image: image, kind: NasKind.movie);
  final videos = [
    for (final e in entries)
      if (e.isVideo) e.name,
  ];
  if (videos.isNotEmpty) {
    return (
      image: image,
      kind: isEpisodes(videos) ? NasKind.series : NasKind.movie,
    );
  }
  final parent = path.split('/').last;
  final seasons = [
    for (final e in entries)
      if (e.isDirectory && !isCoverFolder(e) && isSeasonFolder(e.name, parent))
        e,
  ]..sort((a, b) => a.name.compareTo(b.name));
  // Liegt das Bild erst bei den Staffeln, genügt ein Blick in die ersten.
  for (final season in seasons.take(3)) {
    if (image != null) break;
    image = await findNasCover(await list(season.path), list: list);
  }
  return (image: image, kind: seasons.isEmpty ? null : NasKind.series);
}

final nasFolderCoverProvider = FutureProvider.autoDispose
    .family<({String? image, NasKind? kind}), NasPath>(
      (ref, at) => describeNasFolder(
        at.path,
        list: (path) => _list(ref, at.serverId, path),
      ),
    );

/// Cover zu einer Videodatei.
final nasVideoCoverProvider = FutureProvider.autoDispose
    .family<String?, NasPath>((ref, at) async {
      final slash = at.path.lastIndexOf('/');
      final entries = await _list(
        ref,
        at.serverId,
        slash <= 0 ? '/' : at.path.substring(0, slash),
      );
      return findNasCover(
        entries,
        video: at.path.substring(slash + 1),
        list: (path) => _list(ref, at.serverId, path),
      );
    });

/// Adresse, unter der die Oberfläche ein Bild vom NAS lädt.
final nasImageUrlProvider = FutureProvider.autoDispose.family<String, NasPath>((
  ref,
  at,
) async {
  final url = await ref.read(nasProxyProvider).urlFor(at.serverId, at.path);
  return url.toString();
});

/// Wie viele Videos eines Ordners, einer Staffel oder Serie schon gesehen
/// wurden. `null`, solange nichts davon angefangen wurde.
final nasFolderProgressProvider = FutureProvider.autoDispose
    .family<({int watched, int total})?, NasPath>((ref, at) async {
      final all = await ref.watch(nasProgressProvider.future);
      final base = at.path.endsWith('/') ? at.path : '${at.path}/';
      final prefix = '${at.serverId}:$base';
      final mine = [
        for (final e in all.entries)
          if (e.key.startsWith(prefix)) e.value,
      ];
      // Erst wenn etwas angefangen wurde, lohnt der Blick in den Ordner.
      if (mine.isEmpty) return null;
      var total = 0;
      Future<void> count(String path, int depth) async {
        for (final e in await _list(ref, at.serverId, path)) {
          if (total >= 1000) return;
          if (e.isVideo) {
            total++;
          } else if (e.isDirectory && depth < 3 && !isCoverFolder(e)) {
            await count(e.path, depth + 1);
          }
        }
      }

      try {
        await count(at.path, 0);
      } on Object {
        return null;
      }
      if (total == 0) return null;
      final watched = mine.where((p) => p.watched).length;
      return (watched: watched > total ? total : watched, total: total);
    });
