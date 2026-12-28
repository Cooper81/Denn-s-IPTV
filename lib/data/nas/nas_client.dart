import 'dart:typed_data';

/// Ein Eintrag in einem Ordner oder eine Freigabe.
class NasEntry {
  const NasEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = 0,
  });

  final String name;

  /// Pfad ab der Wurzel des Servers, mit "/" getrennt, zum Beispiel
  /// "/Filme/Serien/Folge1.mkv".
  final String path;
  final bool isDirectory;
  final int size;

  static const videoExtensions = {
    'mkv',
    'mp4',
    'm4v',
    'avi',
    'mov',
    'wmv',
    'ts',
    'm2ts',
    'mpg',
    'mpeg',
    'webm',
    'flv',
    // DVD-Abbilder: der Player liest sie als MPEG-Strom.
    'iso',
  };

  bool get isVideo =>
      !isDirectory &&
      videoExtensions.contains(name.split('.').last.toLowerCase());
}

/// Zugriff auf einen SMB-Server. Getrennt, damit sich die Oberfläche und der
/// Proxy ohne echtes NAS testen lassen.
abstract class NasClient {
  /// Inhalt des Pfads. "/" liefert die Freigaben.
  Future<List<NasEntry>> list(String path);

  /// Größe der Datei in Bytes.
  Future<int> sizeOf(String path);

  /// Liest die Bytes von [start] bis [end] (ausschließlich).
  Stream<Uint8List> read(String path, int start, int end);

  /// Legt den Ordner samt fehlender Elternordner an. Ein vorhandener Ordner
  /// ist kein Fehler. Unter "/" selbst lässt sich nichts anlegen, dort liegen
  /// nur die Freigaben.
  Future<void> makeDirectories(String path);

  /// Größe der Datei oder `null`, wenn es sie nicht gibt.
  Future<int?> sizeOrNull(String path);

  /// Öffnet die Datei zum Schreiben. Mit [truncate] wird sie vorher geleert.
  Future<NasWriter> openWrite(String path, {required bool truncate});

  /// Benennt die Datei um und ersetzt dabei eine vorhandene.
  Future<void> rename(String from, String to);

  /// Löscht die Datei. Eine fehlende Datei ist kein Fehler.
  Future<void> delete(String path);

  /// Entfernt den Ordner, aber nur, wenn er leer ist. Reste, die das NAS selbst
  /// anlegt (etwa "@eaDir" oder "Thumbs.db"), zählen nicht.
  Future<void> deleteEmptyFolder(String path);

  Future<void> close();
}

/// Schreibzugriff auf eine Datei auf dem NAS.
abstract class NasWriter {
  Future<void> write(Uint8List data, int offset);

  Future<void> close();
}

/// Löscht den Ordner mit allem, was darin liegt. Die Freigabe selbst (ein Pfad
/// mit nur einem Teil, etwa "/Medien") und "/" bleiben, dort passiert nichts.
Future<void> deleteFolderTree(NasClient client, String path) async {
  final clean = path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;
  if (clean.split('/').where((p) => p.isNotEmpty).length < 2) return;
  for (final e in await client.list(clean)) {
    if (e.name == '.' || e.name == '..') continue;
    if (e.isDirectory) {
      await deleteFolderTree(client, e.path);
    } else {
      await client.delete(e.path);
    }
  }
  await client.deleteEmptyFolder(clean);
}
