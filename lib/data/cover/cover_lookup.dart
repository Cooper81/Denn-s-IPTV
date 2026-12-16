import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../repositories/settings_repository.dart';

/// Sucht zu einem Titel ein passendes Cover im Internet. Serien findet TVmaze
/// ohne Zugang. Für Filme (und genauere Treffer bei Serien) nutzt die App
/// The Movie Database, wenn der Nutzer dort einen eigenen kostenlosen
/// Schlüssel eingetragen hat. Gefundene Adressen werden gespeichert, damit
/// jeder Titel nur einmal angefragt wird. Gesendet wird nur der bereinigte
/// Titel mit Jahr.
class CoverLookup {
  CoverLookup(
    this._settings, {
    Dio? dio,
    Uri? tvmaze,
    Uri? tmdb,
    Uri? tmdbImages,
  }) : _dio = dio ?? Dio(),
       _tvmaze = tvmaze ?? Uri.parse('https://api.tvmaze.com'),
       _tmdb = tmdb ?? Uri.parse('https://api.themoviedb.org/3'),
       _tmdbImages = tmdbImages ?? Uri.parse('https://image.tmdb.org/t/p/w342');

  final SettingsRepository _settings;
  final Dio _dio;
  final Uri _tvmaze;
  final Uri _tmdb;
  final Uri _tmdbImages;

  /// Schlüssel für TMDB in den Einstellungen.
  static const tmdbKeySetting = 'tmdb.key';

  static const _key = 'covers';
  Map<String, String>? _saved;
  final _misses = <String>{};
  final _running = <String, Future<String?>>{};

  /// Vorsätze wie "4K-DE-DV - " oder "XXX - ", das Jahr und Klammern fallen
  /// weg: "4K-DE-DV - Practical Magic (1998)" wird "Practical Magic".
  static ({String name, int? year}) clean(String raw) {
    var text = raw.trim();
    final year = RegExp(r'[\(\[]((?:19|20)\d{2})[\)\]]').firstMatch(text);
    text = text
        .replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ')
        .replaceFirst(RegExp(r'^[A-Z0-9+]{1,5}(?:-[A-Z0-9+]{1,5})*\s+-\s+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return (name: text, year: year == null ? null : int.parse(year.group(1)!));
  }

  static String _norm(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9äöüß]+'), ' ').trim();

  /// Adresse eines Covers oder `null`, wenn nichts Passendes gefunden wurde.
  Future<String?> find(String title, {required bool series}) {
    final id = '${series ? 's' : 'm'}:${_norm(title)}';
    if (_misses.contains(id)) return Future.value();
    return _running[id] ??= _find(id, title, series: series).whenComplete(() {
      // Kein Rückgabewert: remove() liefert dieses Future selbst zurück,
      // darauf würde whenComplete ewig warten.
      _running.remove(id);
    });
  }

  Future<String?> _find(String id, String title, {required bool series}) async {
    final saved = _saved ??= await _load();
    if (saved[id] case final url?) return url;
    final cleaned = clean(title);
    final tmdbKey = (await _settings.readAll())[tmdbKeySetting]?.trim();
    // Ein Vorsatz wie "NCIS - " gehört manchmal zum Titel: dann gilt der
    // ganze Text.
    final candidates = {
      cleaned.name,
      title.replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ').trim(),
    }.where((c) => c.isNotEmpty);
    try {
      for (final name in candidates) {
        final url = await _search(
          name,
          cleaned.year,
          series: series,
          tmdbKey: tmdbKey,
        );
        if (url != null) {
          saved[id] = url;
          await _settings.write(_key, jsonEncode(saved));
          return url;
        }
      }
    } on Object {
      // Kein Netz: später noch einmal versuchen.
      return null;
    }
    _misses.add(id);
    return null;
  }

  Future<String?> _search(
    String name,
    int? year, {
    required bool series,
    required String? tmdbKey,
  }) async {
    final wanted = _norm(name);
    bool yearFits(int? released) =>
        year == null || released == null || (released - year).abs() <= 1;
    if (tmdbKey != null && tmdbKey.isNotEmpty) {
      // TMDB zeigt zwei Zugänge an: den kurzen API-Schlüssel und das lange
      // Lesezugriffstoken. Das Token gehört in den Kopf der Anfrage.
      final token = tmdbKey.length > 40;
      final json = await _get(
        _tmdb.replace(
          path: '${_tmdb.path}/search/${series ? 'tv' : 'movie'}',
          queryParameters: {
            if (!token) 'api_key': tmdbKey,
            'query': name,
            'language': 'de-DE',
          },
        ),
        bearer: token ? tmdbKey : null,
      );
      final results = json is Map ? json['results'] : null;
      if (results is List) {
        for (final item in results) {
          if (item is! Map || item['poster_path'] is! String) continue;
          final names = [
            item[series ? 'name' : 'title'],
            item[series ? 'original_name' : 'original_title'],
          ].whereType<String>().map(_norm);
          final date = '${item[series ? 'first_air_date' : 'release_date']}';
          if (names.contains(wanted) &&
              yearFits(DateTime.tryParse(date)?.year)) {
            return '$_tmdbImages${item['poster_path']}';
          }
        }
      }
      return null;
    }
    if (!series) return null;
    final json = await _get(
      _tvmaze.replace(
        path: '${_tvmaze.path}/search/shows',
        queryParameters: {'q': name},
      ),
    );
    if (json is! List) return null;
    for (final item in json) {
      final show = item is Map ? item['show'] : null;
      if (show is! Map || _norm('${show['name']}') != wanted) continue;
      final image = show['image'];
      final url = image is Map ? image['medium'] : null;
      if (url is String &&
          yearFits(DateTime.tryParse('${show['premiered']}')?.year)) {
        return url.replaceFirst('http://', 'https://');
      }
    }
    return null;
  }

  Future<Object?> _get(Uri uri, {String? bearer}) async {
    final response = await _dio.getUri<Object?>(
      uri,
      options: Options(
        headers: {if (bearer != null) 'Authorization': 'Bearer $bearer'},
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
      ),
    );
    final body = response.data;
    // Dio liefert JSON je nach Antwort schon fertig gelesen.
    return body is String ? jsonDecode(body) : body;
  }

  Future<Map<String, String>> _load() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return {};
    try {
      final json = jsonDecode(text);
      return {
        if (json is Map)
          for (final e in json.entries)
            if (e.value is String) '${e.key}': e.value as String,
      };
    } on FormatException {
      return {};
    }
  }
}
