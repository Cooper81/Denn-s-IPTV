import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/providers.dart';
import '../../data/recording/recording_manager.dart';
import '../catalog/catalog_providers.dart';
import '../player/playback.dart';

/// Speicherort der Aufnahmen. Austauschbar für Tests.
final recordingDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final base = Platform.isAndroid
        ? await getExternalStorageDirectory()
        : await getDownloadsDirectory();
    final root = base ?? await getApplicationDocumentsDirectory();
    return Directory(
      p.join(root.path, Platform.isAndroid ? 'recordings' : 'Denns IPTV'),
    );
  },
);

/// Plant und nimmt auf, solange ein Profil angemeldet und die App offen ist.
final recordingManagerProvider = Provider<RecordingManager?>((ref) {
  final session = ref.watch(currentSessionProvider);
  if (session == null) return null;
  final manager = RecordingManager(
    settings: ref.watch(settingsRepositoryProvider),
    profileId: session.profileId,
    directory: ref.watch(recordingDirectoryProvider),
    resolveUri: session.credentials.liveUri,
  );
  unawaited(manager.load());
  ref.onDispose(manager.dispose);
  return manager;
});

extension PlayRecording on WidgetRef {
  Future<void> playRecording(BuildContext context, Recording recording) async {
    final manager = read(recordingManagerProvider);
    if (manager == null || recording.bytes == 0) return;
    final file = await manager.fileOf(recording);
    if (!context.mounted) return;
    await read(playbackLauncherProvider)(
      context,
      PlaybackRequest(
        uri: Uri.file(file.path),
        title: recording.title,
        subtitle: recording.channelName,
        isLive: false,
      ),
    );
  }
}
