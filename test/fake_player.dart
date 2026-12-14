import 'package:denns_iptv/core/platform/device_levels.dart';
import 'package:denns_iptv/core/platform/window_fullscreen.dart';
import 'package:denns_iptv/features/player/media_tracks.dart';
import 'package:denns_iptv/features/player/player_engine.dart';
import 'package:denns_iptv/features/player/player_settings.dart';
import 'package:material_ui/material_ui.dart';

/// Abspieltechnik ohne libmpv. Der Test bestimmt, was der Stream tut.
class FakeEngine extends PlayerEngine {
  final opened =
      <({String path, Duration? startAt, PlayerSettings settings})>[];
  final calls = <String>[];
  BoxFit? fit;
  bool disposed = false;

  /// Der Stream läuft bis zu dieser Stelle.
  void playTo(Duration time, {Duration? total}) {
    if (total != null) duration.value = total;
    position.value = time;
  }

  void drop() => onCompleted?.call();

  void fail() => onFailed?.call();

  @override
  Future<void> open(
    Uri uri,
    PlayerSettings settings, {
    Duration? startAt,
  }) async {
    position.value = Duration.zero;
    duration.value = Duration.zero;
    tracks.value = const MediaTracks();
    opened.add((path: uri.path, startAt: startAt, settings: settings));
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek ${position.inSeconds}');

  @override
  Future<void> setSpeed(double speed) async => calls.add('speed $speed');

  @override
  Future<void> selectAudio(String id) async {
    calls.add('audio $id');
    final old = tracks.value;
    tracks.value = MediaTracks(
      audio: old.audio,
      subtitles: old.subtitles,
      audioId: id,
      subtitleId: old.subtitleId,
    );
  }

  @override
  Future<void> selectSubtitle(String? id) async {
    calls.add('subtitle $id');
    final old = tracks.value;
    tracks.value = MediaTracks(
      audio: old.audio,
      subtitles: old.subtitles,
      audioId: old.audioId,
      subtitleId: id,
    );
  }

  @override
  Future<void> setDecoder(VideoDecoder decoder) async =>
      calls.add('decoder ${decoder.name}');

  @override
  Future<void> setVolume(double volume) async =>
      calls.add('volume ${volume.round()}');

  @override
  Widget buildVideo(BoxFit fit) {
    this.fit = fit;
    return const SizedBox.expand(key: ValueKey('video'));
  }

  @override
  Future<void> dispose() {
    disposed = true;
    return super.dispose();
  }
}

class FakeLevels implements DeviceLevels {
  double currentBrightness = 0.5;
  double currentVolume = 0.5;
  bool wasReset = false;

  @override
  Future<double> get brightness async => currentBrightness;

  @override
  Future<double> get volume async => currentVolume;

  @override
  Future<void> setBrightness(double value) async => currentBrightness = value;

  @override
  Future<void> setVolume(double value) async => currentVolume = value;

  @override
  Future<void> resetBrightness() async => wasReset = true;
}

class FakeWindow implements WindowFullscreen {
  bool active = false;

  @override
  Future<bool> get isActive async => active;

  @override
  Future<void> set(bool active) async => this.active = active;
}
