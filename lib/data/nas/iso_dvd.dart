import 'dart:typed_data';

/// Ein Stück einer Datei: [length] Bytes ab [offset].
class FileSegment {
  const FileSegment(this.offset, this.length);

  final int offset;
  final int length;

  @override
  bool operator ==(Object other) =>
      other is FileSegment && other.offset == offset && other.length == length;

  @override
  int get hashCode => Object.hash(offset, length);

  @override
  String toString() => '$offset:$length';
}

/// Liest die Bytes von [start] bis [end] (ausschließlich).
typedef ByteReader = Future<Uint8List> Function(int start, int end);

const _sector = 2048;

/// Eine Datei im Dateisystem der ISO.
class _IsoEntry {
  const _IsoEntry(this.name, this.lba, this.size, this.isDirectory);

  final String name;
  final int lba;
  final int size;
  final bool isDirectory;
}

int _u32(Uint8List b, int at) =>
    b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24);

/// Der Inhalt eines Ordners im ISO-9660-Dateisystem.
Future<List<_IsoEntry>> _listDirectory(
  ByteReader read,
  int lba,
  int size,
) async {
  // Verzeichnisse sind klein, ein Schutz gegen kaputte Abbilder.
  final length = size.clamp(0, 1 << 20);
  final data = await read(lba * _sector, lba * _sector + length);
  final entries = <_IsoEntry>[];
  var at = 0;
  while (at < data.length) {
    final record = data[at];
    // Der Rest eines Sektors ist mit Nullen aufgefüllt.
    if (record == 0) {
      at = (at ~/ _sector + 1) * _sector;
      continue;
    }
    if (at + record > data.length || record < 34) break;
    final nameLength = data[at + 32];
    final raw = String.fromCharCodes(data.sublist(at + 33, at + 33 + nameLength));
    final flags = data[at + 25];
    if (nameLength > 1 || (raw != '\u0000' && raw != '\u0001')) {
      // "VTS_01_1.VOB;1": ohne die Versionsnummer.
      final name = raw.contains(';') ? raw.substring(0, raw.indexOf(';')) : raw;
      entries.add(
        _IsoEntry(name, _u32(data, at + 2), _u32(data, at + 10), flags & 2 != 0),
      );
    }
    at += record;
  }
  return entries;
}

final _titleVob = RegExp(r'^VTS_(\d\d)_[1-9]\.VOB$', caseSensitive: false);

/// Der Hauptfilm einer DVD-ISO: die Stücke des größten Titels in der richtigen
/// Reihenfolge. `null`, wenn das keine DVD mit lesbarem ISO-9660-Dateisystem
/// ist, dann bleibt nur, die Datei im Ganzen abzuspielen.
Future<List<FileSegment>?> isoDvdMovie(ByteReader read) async {
  try {
    final header = await read(16 * _sector, 17 * _sector);
    // Kennung "CD001" im ersten Volume-Descriptor.
    if (header.length < 190 ||
        header[0] != 1 ||
        String.fromCharCodes(header.sublist(1, 6)) != 'CD001') {
      return null;
    }
    final root = await _listDirectory(
      read,
      _u32(header, 156 + 2),
      _u32(header, 156 + 10),
    );
    final videoTs = root
        .where((e) => e.isDirectory && e.name.toUpperCase() == 'VIDEO_TS')
        .firstOrNull;
    if (videoTs == null) return null;
    final files = await _listDirectory(read, videoTs.lba, videoTs.size);
    final titles = <String, List<_IsoEntry>>{};
    for (final file in files) {
      if (file.isDirectory) continue;
      final match = _titleVob.firstMatch(file.name);
      if (match != null) (titles[match[1]!] ??= []).add(file);
    }
    if (titles.isEmpty) return null;
    int size(List<_IsoEntry> parts) => parts.fold(0, (sum, e) => sum + e.size);
    final main = titles.values.reduce((a, b) => size(b) > size(a) ? b : a)
      ..sort((a, b) => a.name.toUpperCase().compareTo(b.name.toUpperCase()));
    return [for (final part in main) FileSegment(part.lba * _sector, part.size)];
  } on Object {
    return null;
  }
}
