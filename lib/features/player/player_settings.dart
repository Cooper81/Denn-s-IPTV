import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

enum PictureFormat {
  fit('Original'),
  fill('Strecken'),
  zoom('Zoom'),
  wide('16:9');

  const PictureFormat(this.label);

  final String label;
}

enum LiveFormat {
  ts('TS (schneller Start)', 'ts'),
  hls('HLS (stabiler im WLAN)', 'm3u8');

  const LiveFormat(this.label, this.extension);

  final String label;
  final String extension;
}

enum VideoDecoder {
  hardware('Hardware (empfohlen)'),
  software('Software');

  const VideoDecoder(this.label);

  final String label;
}

/// Was sich der Player über einzelne Titel hinaus merkt.
class PlayerSettings {
  const PlayerSettings({
    this.format = PictureFormat.fit,
    this.decoder = VideoDecoder.hardware,
    this.volume = 100,
    this.audioLanguage = 'de',
    this.subtitleLanguage,
    this.liveFormat = LiveFormat.ts,
    this.autoNext = true,
    this.introSkipSeconds = 85,
    this.backdropBrightness = 2,
  });

  factory PlayerSettings.fromMap(Map<String, String> values) {
    const standard = PlayerSettings();
    return PlayerSettings(
      format:
          PictureFormat.values.asNameMap()[values[_format]] ?? standard.format,
      decoder:
          VideoDecoder.values.asNameMap()[values[_decoder]] ?? standard.decoder,
      volume: (double.tryParse(values[_volume] ?? '') ?? standard.volume).clamp(
        0,
        100,
      ),
      audioLanguage: values[_audio] ?? standard.audioLanguage,
      subtitleLanguage: values[_subtitle],
      liveFormat:
          LiveFormat.values.asNameMap()[values[_liveFormat]] ??
          standard.liveFormat,
      autoNext: values[_autoNext] == null
          ? standard.autoNext
          : values[_autoNext] == 'true',
      introSkipSeconds:
          (int.tryParse(values[_intro] ?? '') ?? standard.introSkipSeconds)
              .clamp(10, 300),
      backdropBrightness:
          (int.tryParse(values[_backdrop] ?? '') ??
                  standard.backdropBrightness)
              .clamp(0, 4),
    );
  }

  static const _format = 'player.format';
  static const _decoder = 'player.decoder';
  static const _volume = 'player.volume';
  static const _audio = 'player.audio_language';
  static const _subtitle = 'player.subtitle_language';
  static const _liveFormat = 'player.live_format';
  static const _autoNext = 'player.auto_next';
  static const _intro = 'player.intro_skip';
  static const _backdrop = 'ui.backdrop_brightness';

  final PictureFormat format;
  final VideoDecoder decoder;

  /// 0 bis 100, nur auf dem Desktop. Sonst gilt die Lautstärke des Geräts.
  final double volume;
  final String audioLanguage;

  /// `null` heißt: keine Untertitel.
  final String? subtitleLanguage;

  /// Datenformat der Live-Streams.
  final LiveFormat liveFormat;

  /// Die nächste Folge beginnt nach dem Ende von selbst.
  final bool autoNext;

  /// So weit springt „Intro überspringen“ vor.
  final int introSkipSeconds;

  /// Helligkeit der Leuchtflecken im Hintergrund, 0 (dunkel) bis 4 (hell).
  final int backdropBrightness;

  Map<String, String?> toMap() => {
    _format: format.name,
    _decoder: decoder.name,
    _volume: '$volume',
    _audio: audioLanguage,
    _subtitle: subtitleLanguage,
    _liveFormat: liveFormat.name,
    _autoNext: '$autoNext',
    _intro: '$introSkipSeconds',
    _backdrop: '$backdropBrightness',
  };

  PlayerSettings copyWith({
    PictureFormat? format,
    VideoDecoder? decoder,
    double? volume,
    String? audioLanguage,
    String? Function()? subtitleLanguage,
    LiveFormat? liveFormat,
    bool? autoNext,
    int? introSkipSeconds,
    int? backdropBrightness,
  }) => PlayerSettings(
    format: format ?? this.format,
    decoder: decoder ?? this.decoder,
    volume: volume ?? this.volume,
    audioLanguage: audioLanguage ?? this.audioLanguage,
    subtitleLanguage: subtitleLanguage == null
        ? this.subtitleLanguage
        : subtitleLanguage(),
    liveFormat: liveFormat ?? this.liveFormat,
    autoNext: autoNext ?? this.autoNext,
    introSkipSeconds: introSkipSeconds ?? this.introSkipSeconds,
    backdropBrightness: backdropBrightness ?? this.backdropBrightness,
  );
}

final playerSettingsProvider =
    AsyncNotifierProvider<PlayerSettingsController, PlayerSettings>(
      PlayerSettingsController.new,
    );

class PlayerSettingsController extends AsyncNotifier<PlayerSettings> {
  Future<void> _pending = Future.value();

  @override
  Future<PlayerSettings> build() async => PlayerSettings.fromMap(
    await ref.watch(settingsRepositoryProvider).readAll(),
  );

  void change(PlayerSettings settings) {
    final old = (state.value ?? const PlayerSettings()).toMap();
    state = AsyncData(settings);
    final repository = ref.read(settingsRepositoryProvider);
    // Nacheinander, damit der letzte Wert gewinnt.
    _pending = _pending.then((_) async {
      for (final MapEntry(:key, :value) in settings.toMap().entries) {
        if (old[key] != value) await repository.write(key, value);
      }
    });
  }
}
