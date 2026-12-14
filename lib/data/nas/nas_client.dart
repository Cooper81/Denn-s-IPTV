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

  Future<void> close();
}
