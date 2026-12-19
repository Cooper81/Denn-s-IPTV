import '../../data/nas/device_folder.dart';
import '../../data/recording/frame_grabber.dart';
import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/providers.dart';
import '../../data/recording/recording_manager.dart';
import '../catalog/catalog_providers.dart';
import '../downloads/download_folder.dart' show isWritableDirectory;
import '../downloads/download_folder.dart' show deviceFolderName;
import '../nas/nas_providers.dart';
import '../player/playback.dart';

const _folderKey = 'recording.directory';
const _nasKey = 'recording.nas';

/// Der selbst gewählte Ordner der Aufnahmen, `null` heißt Standard.
final customRecordingFolderProvider =
    AsyncNotifierProvider<CustomRecordingFolder, String?>(
      CustomRecordingFolder.new,
    );

class CustomRecordingFolder extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    final value = (await ref
        .watch(settingsRepositoryProvider)
        .readAll())[_folderKey];
    return value == null || value.isEmpty ? null : value;
  }

  /// Gibt `false` zurück, wenn dort nicht geschrieben werden kann. Bestehende
  /// Aufnahmen bleiben, wo sie sind.
  Future<bool> set(String? path) async {
    if (path != null && !await isWritableDirectory(path)) return false;
    await ref.read(settingsRepositoryProvider).write(_folderKey, path);
    state = AsyncData(path);
    return true;
  }
}

/// Das NAS-Ziel der Aufnahmen, `null` heißt Gerät.
final nasRecordTargetProvider =
    AsyncNotifierProvider<NasRecordTargetController, NasRecordTarget?>(
      NasRecordTargetController.new,
    );

class NasRecordTargetController extends AsyncNotifier<NasRecordTarget?> {
  @override
  Future<NasRecordTarget?> build() async {
    final text = (await ref
        .watch(settingsRepositoryProvider)
        .readAll())[_nasKey];
    if (text == null) return null;
    try {
      return NasRecordTarget.fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  Future<void> set(NasRecordTarget? target) async {
    await ref
        .read(settingsRepositoryProvider)
        .write(_nasKey, target == null ? null : jsonEncode(target.toJson()));
    state = AsyncData(target);
  }
}

/// Anzeige für die Einstellungen: wohin neue Aufnahmen gehen.
final recordingFolderLabelProvider = FutureProvider<String>((ref) async {
  final nas = await ref.watch(nasRecordTargetProvider.future);
  if (nas != null && isDeviceFolder(nas.serverId)) {
    final folders = DeviceFolders(ref.watch(settingsRepositoryProvider));
    return deviceFolderName(await folders.treeOf(nas.serverId) ?? '');
  }
  if (nas != null) {
    final servers = await ref.watch(nasServersProvider.future);
    final name =
        servers.where((s) => s.id == nas.serverId).firstOrNull?.name ??
        tr('NAS (gelöscht)');
    return 'NAS „$name“ · ${nas.folder}';
  }
  final custom = await ref.watch(customRecordingFolderProvider.future);
  if (custom != null) return custom;
  return tr('Standard · {0}', [
    (await ref.read(recordingDirectoryProvider)()).path,
  ]);
});

/// Speicherort der Aufnahmen auf dem Gerät: der gewählte Ordner oder der
/// Standard. Austauschbar für Tests.
final recordingDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final custom = await ref.read(customRecordingFolderProvider.future);
    if (custom != null) return Directory(custom);
    final base = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : await getDownloadsDirectory();
    final root = base ?? await getApplicationDocumentsDirectory();
    return Directory(
      p.join(root.path, Platform.isAndroid ? 'recordings' : 'Denns IPTV'),
    );
  },
);

/// Holt ein Bild aus einem Video, austauschbar für Tests.
final frameGrabberProvider = Provider((ref) => grabFrame);

/// Plant und nimmt auf, solange ein Profil angemeldet und die App offen ist.
final Provider<RecordingManager?> recordingManagerProvider = Provider((ref) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return null;
  late final RecordingManager manager;
  manager = RecordingManager(
    settings: ref.watch(settingsRepositoryProvider),
    profileId: session.profileId,
    directory: ref.watch(recordingDirectoryProvider),
    resolveUri: session.credentials.liveUri,
    nasTarget: () => ref.read(nasRecordTargetProvider.future),
    nasClient: (id) => ref.read(nasConnectionsProvider).clientFor(id),
    grabImage: (recording) async {
      final grab = ref.read(frameGrabberProvider);
      if (recording.isOnNas) {
        return grab(
          await ref
              .read(nasProxyProvider)
              .urlFor(recording.nasServerId!, recording.nasPath!),
        );
      }
      return grab(Uri.file((await manager.fileOf(recording)).path));
    },
  );
  unawaited(manager.load());
  ref.onDispose(manager.dispose);
  return manager;
});

extension PlayRecording on WidgetRef {
  Future<void> playRecording(BuildContext context, Recording recording) async {
    final manager = read(recordingManagerProvider);
    if (manager == null || recording.bytes == 0) return;
    final Uri uri;
    if (recording.isOnNas) {
      // Vom NAS über den lokalen Proxy, damit Spulen funktioniert.
      uri = await read(nasProxyProvider)
          .urlFor(recording.nasServerId!, recording.nasPath!);
    } else {
      uri = Uri.file((await manager.fileOf(recording)).path);
    }
    if (!context.mounted) return;
    await read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: uri,
        title: recording.title,
        subtitle: recording.channelName,
        isLive: false,
      ),
    );
  }
}
