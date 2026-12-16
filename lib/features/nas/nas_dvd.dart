// Filme, die als DVD-Ordner auf dem NAS liegen: VIDEO_TS mit VOB-Dateien.
import '../../data/nas/nas_client.dart';

/// Eine Datei des Films. "VTS_01_0.VOB" ist das Menü und zählt nicht.
final _titleVob = RegExp(r'^VTS_(\d\d)_[1-9]\.VOB$', caseSensitive: false);

bool isDvdFolder(NasEntry entry) =>
    entry.isDirectory && entry.name.toUpperCase() == 'VIDEO_TS';

/// Ordner, die zur DVD gehören und nicht einzeln gezeigt werden.
bool isDvdPart(NasEntry entry) =>
    isDvdFolder(entry) ||
    (entry.isDirectory && entry.name.toUpperCase() == 'AUDIO_TS');

bool _isTitleVob(NasEntry entry) =>
    !entry.isDirectory && _titleVob.hasMatch(entry.name);

/// Ob der Ordner mit dem Inhalt [entries] eine DVD ist.
bool isDvd(List<NasEntry> entries) =>
    entries.any(isDvdFolder) || entries.any(_isTitleVob);

/// Die Teile des Hauptfilms in ihrer Reihenfolge: der größte Titel der DVD.
/// `null`, wenn der Ordner keine DVD ist.
Future<List<String>?> dvdMovie(
  List<NasEntry> entries, {
  required Future<List<NasEntry>> Function(String path) list,
}) async {
  final inner = entries.where(isDvdFolder).firstOrNull;
  final files = inner == null ? entries : await list(inner.path);
  final titles = <String, List<NasEntry>>{};
  for (final file in files.where(_isTitleVob)) {
    (titles[_titleVob.firstMatch(file.name)![1]!] ??= []).add(file);
  }
  if (titles.isEmpty) return null;
  int size(List<NasEntry> parts) => parts.fold(0, (sum, e) => sum + e.size);
  final main = titles.values.reduce((a, b) => size(b) > size(a) ? b : a)
    ..sort((a, b) => a.name.toUpperCase().compareTo(b.name.toUpperCase()));
  return [for (final part in main) part.path];
}
