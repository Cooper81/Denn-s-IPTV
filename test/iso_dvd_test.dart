import 'dart:io';
import 'dart:typed_data';

import 'package:denns_iptv/data/nas/iso_dvd.dart';
import 'package:denns_iptv/data/nas/nas_client.dart';
import 'package:denns_iptv/data/nas/nas_proxy.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ein Eintrag im Verzeichnis einer ISO.
List<int> _record(String name, int lba, int size, {bool dir = false}) {
  final id = name.codeUnits;
  var length = 33 + id.length;
  if (length.isOdd) length++;
  final b = Uint8List(length);
  b[0] = length;
  for (var i = 0; i < 4; i++) {
    b[2 + i] = (lba >> (8 * i)) & 0xff;
    b[10 + i] = (size >> (8 * i)) & 0xff;
  }
  b[25] = dir ? 2 : 0;
  b[32] = id.length;
  b.setRange(33, 33 + id.length, id);
  return b;
}

/// Eine kleine DVD-ISO: Menü, Titel 1 in zwei Stücken (zusammen 6 Sektoren) und
/// ein kürzerer Titel 2.
Uint8List _iso() {
  final data = Uint8List(40 * 2048);
  void put(int sector, List<int> bytes) =>
      data.setRange(sector * 2048, sector * 2048 + bytes.length, bytes);
  // Volume-Descriptor mit dem Eintrag des Wurzelordners ab Byte 156.
  final pvd = Uint8List(2048)
    ..[0] = 1
    ..setRange(1, 6, 'CD001'.codeUnits)
    ..setRange(156, 190, _record('\u0000', 20, 2048, dir: true).take(34));
  put(16, pvd);
  put(20, _record('VIDEO_TS', 21, 2048, dir: true));
  put(21, [
    ..._record('VIDEO_TS.IFO;1', 30, 2048),
    ..._record('VTS_01_0.VOB;1', 31, 2048),
    ..._record('VTS_01_1.VOB;1', 32, 4 * 2048),
    ..._record('VTS_01_2.VOB;1', 36, 2 * 2048),
    ..._record('VTS_02_1.VOB;1', 38, 2048),
    ..._record('VTS_01_0.IFO;1', 39, 2048),
  ]);
  // Inhalt erkennbar machen: Sektor n beginnt mit der Zahl n.
  for (var s = 30; s < 39; s++) {
    data[s * 2048] = s;
  }
  // IFO von Titel 1 mit drei Tonspuren: AC3 Englisch, AC3 Deutsch, DTS
  // Französisch, dazu eine vierte ohne Sprachangabe.
  final ifo = Uint8List(2048)
    ..setRange(0, 12, 'DVDVIDEO-VTS'.codeUnits)
    ..[0x203] = 4
    ..setRange(0x204, 0x204 + 4, [0x04, 0, 0x65, 0x6e]) // en
    ..setRange(0x20c, 0x20c + 4, [0x04, 0, 0x64, 0x65]) // de
    ..setRange(0x214, 0x214 + 4, [0xC4, 0, 0x66, 0x72]) // fr (DTS)
    ..setRange(0x21c, 0x21c + 4, [0x00, 0, 0, 0]);
  put(39, ifo);
  return data;
}

class _Local implements NasClient {
  _Local(this.bytes);

  final Uint8List bytes;

  @override
  Future<int> sizeOf(String path) async => bytes.length;

  @override
  Stream<Uint8List> read(String path, int start, int end) =>
      Stream.value(bytes.sublist(start, end));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Der Hauptfilm einer DVD-ISO ist ihr größter Titel', () async {
    final iso = _iso();
    final movie = await isoDvdMovie((s, e) async => iso.sublist(s, e));
    expect(movie!.segments, [
      const FileSegment(32 * 2048, 4 * 2048),
      const FileSegment(36 * 2048, 2 * 2048),
    ]);
    // Stream 128 und 129 sind AC3, 138 die dritte Spur als DTS (136 + 2).
    expect(movie.audioLanguages, {128: 'en', 129: 'de', 138: 'fr'});
  });

  test('Ohne lesbares Dateisystem gibt es keinen Hauptfilm', () async {
    final nothing = Uint8List(40 * 2048);
    expect(await isoDvdMovie((s, e) async => nothing.sublist(s, e)), isNull);
    // Zu kurz: das Lesen schlägt fehl.
    expect(await isoDvdMovie((s, e) async => throw StateError('aus')), isNull);
  });

  test('Der Proxy reicht Stücke einer Datei als eine weiter', () async {
    HttpOverrides.global = null;
    final iso = _iso();
    final proxy = NasProxy((_) async => _Local(iso));
    addTearDown(proxy.close);
    final movie = (await isoDvdMovie((s, e) async => iso.sublist(s, e)))!;
    final url = await proxy.urlForSegments(
      1,
      '/Filme/Film.iso',
      movie.segments,
      audio: movie.audioLanguages,
    );
    expect(url.pathSegments.last, 'Film.iso.vob');
    // Die Sprachen reisen in der Adresse mit zum Player.
    expect(url.queryParameters['a'], '128:en,129:de,138:fr');
    final client = HttpClient();
    addTearDown(client.close);
    Future<List<int>> get(String? range) async {
      final request = await client.getUrl(url);
      if (range != null) request.headers.set('range', range);
      final response = await request.close();
      return response.expand((c) => c).toList();
    }

    final all = await get(null);
    expect(all.length, 6 * 2048);
    // Sektor 32 bis 35 vom ersten Stück, dann 36 und 37 vom zweiten.
    expect([for (var i = 0; i < 6; i++) all[i * 2048]], [32, 33, 34, 35, 36, 37]);
    // Ein Bereich über die Grenze zwischen beiden Stücken.
    final across = await get('bytes=${4 * 2048 - 1}-${4 * 2048}');
    expect(across, [0, 36]);
  });
}
