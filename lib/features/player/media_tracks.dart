import '../../core/l10n/l10n.dart';

/// Ton- oder Untertitelspur eines Streams.
class MediaTrack {
  const MediaTrack(this.id, {this.title, this.language, this.channels});

  final String id;
  final String? title;

  /// Kürzel, wie es im Stream steht, etwa "de", "ger" oder "deu".
  final String? language;
  final int? channels;
}

class MediaTracks {
  const MediaTracks({
    this.audio = const [],
    this.subtitles = const [],
    this.audioId,
    this.subtitleId,
  });

  final List<MediaTrack> audio;
  final List<MediaTrack> subtitles;
  final String? audioId;

  /// `null`, wenn keine Untertitel angezeigt werden.
  final String? subtitleId;
}

/// Kürzel nach ISO 639-1 sowie beide dreistelligen Varianten. Anbieter
/// verwenden sie bunt gemischt.
const _languages = {
  'Deutsch': ['de', 'deu', 'ger'],
  'Englisch': ['en', 'eng'],
  'Französisch': ['fr', 'fra', 'fre'],
  'Italienisch': ['it', 'ita'],
  'Spanisch': ['es', 'spa'],
  'Portugiesisch': ['pt', 'por'],
  'Niederländisch': ['nl', 'nld', 'dut'],
  'Türkisch': ['tr', 'tur'],
  'Polnisch': ['pl', 'pol'],
  'Russisch': ['ru', 'rus'],
  'Ukrainisch': ['uk', 'ukr'],
  'Kroatisch': ['hr', 'hrv', 'scr'],
  'Serbisch': ['sr', 'srp', 'scc'],
  'Bosnisch': ['bs', 'bos'],
  'Slowenisch': ['sl', 'slv'],
  'Albanisch': ['sq', 'sqi', 'alb'],
  'Rumänisch': ['ro', 'ron', 'rum'],
  'Bulgarisch': ['bg', 'bul'],
  'Griechisch': ['el', 'ell', 'gre'],
  'Ungarisch': ['hu', 'hun'],
  'Tschechisch': ['cs', 'ces', 'cze'],
  'Slowakisch': ['sk', 'slk', 'slo'],
  'Dänisch': ['da', 'dan'],
  'Schwedisch': ['sv', 'swe'],
  'Norwegisch': ['no', 'nor', 'nob'],
  'Finnisch': ['fi', 'fin'],
  'Arabisch': ['ar', 'ara'],
  'Persisch': ['fa', 'fas', 'per'],
  'Kurdisch': ['ku', 'kur'],
  'Hebräisch': ['he', 'heb'],
  'Hindi': ['hi', 'hin'],
  'Japanisch': ['ja', 'jpn'],
  'Chinesisch': ['zh', 'zho', 'chi'],
  'Koreanisch': ['ko', 'kor'],
  'Originalton': ['qaa', 'mis', 'mul'],
};

/// "de-AT" und "DE" zählen als "de".
String _base(String code) => code.toLowerCase().split(RegExp('[-_]')).first;

/// Alle Schreibweisen derselben Sprache.
List<String> languageCodes(String code) {
  final base = _base(code);
  return _languages.values.where((codes) => codes.contains(base)).firstOrNull ??
      [base];
}

String? languageName(String? code) {
  if (code == null) return null;
  final base = _base(code);
  if (base.isEmpty || base == 'und') return null;
  final name = _languages.entries
      .where((entry) => entry.value.contains(base))
      .firstOrNull
      ?.key;
  return name == null ? base.toUpperCase() : tr(name);
}

/// Beschriftung für die Auswahl, etwa "Deutsch · 5.1 · Hörfilm".
String trackLabel(MediaTrack track, int number) {
  final language = languageName(track.language);
  final title = track.title?.trim() ?? '';
  final channels = switch (track.channels) {
    1 => 'Mono',
    2 => 'Stereo',
    6 => '5.1',
    8 => '7.1',
    _ => null,
  };
  return [
    language ?? (title.isEmpty ? tr('Spur {0}', [number]) : title),
    ?channels,
    if (language != null &&
        title.isNotEmpty &&
        title.toLowerCase() != language.toLowerCase())
      title,
  ].join(' · ');
}
