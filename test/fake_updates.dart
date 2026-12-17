import 'dart:io';

import 'package:denns_iptv/data/update/update_service.dart';
import 'package:dio/dio.dart';
import 'package:pub_semver/pub_semver.dart';

/// Updates ohne Zugriff auf GitHub.
class FakeUpdates extends UpdateService {
  FakeUpdates() : super(target: UpdateTarget.windowsSetup);

  static AppUpdate version(String version) => AppUpdate(
    version: Version.parse(version),
    notes: '• Schneller zappen\n• Fehler behoben',
    file: Uri.parse(
      'https://github.com/Cooper81/Denn-s-IPTV/releases/download/'
      'v$version/denns-iptv-$version-windows-x64-setup.exe',
    ),
    checksums: Uri.parse('https://example.org/SHA256SUMS.txt'),
    size: 100,
  );

  AppUpdate? update;
  String? checkError;

  /// Fehler der nächsten Downloads, danach klappt es.
  final downloadErrors = <String>[];
  int checks = 0;
  File? installed;

  /// Wie im Kiosk-Modus mit Hub: kein Download, die Bitte geht an den Hub.
  bool hub = false;
  String? hubError;
  int hubRequests = 0;

  @override
  bool get usesHub => hub;

  @override
  Future<void> requestHubUpdate() async {
    hubRequests++;
    if (hubError case final error?) throw UpdateException(error);
  }

  @override
  Future<AppUpdate?> check() async {
    checks++;
    if (checkError case final error?) throw UpdateException(error);
    return update;
  }

  @override
  Future<File> download(
    AppUpdate update, {
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    onProgress(0.42);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (downloadErrors.isNotEmpty) {
      throw UpdateException(downloadErrors.removeAt(0));
    }
    return File(update.fileName);
  }

  @override
  Future<bool> install(File file) async {
    installed = file;
    return true;
  }
}
