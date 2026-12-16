// Erzeugt Logo, App-Icons und TV-Banner aus assets/branding/logo_source.webp.
// Aufruf: flutter test tool/make_branding_test.dart
// Danach:  dart run flutter_launcher_icons
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const _dark = ui.Color(0xFF05060D);

/// Das Bild liegt auf Schwarz. Die Helligkeit wird zur Deckkraft, so bleiben
/// Kanten und Leuchten auf jedem dunklen Hintergrund sauber.
Future<(ui.Image, ui.Rect)> _load() async {
  final bytes = File('assets/branding/logo_source.webp').readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  final data = (await image.toByteData())!.buffer.asUint8List();
  var left = image.width, top = image.height, right = 0, bottom = 0;
  for (var i = 0; i < data.length; i += 4) {
    var alpha = data[i];
    if (data[i + 1] > alpha) alpha = data[i + 1];
    if (data[i + 2] > alpha) alpha = data[i + 2];
    if (alpha < 8) {
      data.fillRange(i, i + 4, 0);
      continue;
    }
    // Die Farben bleiben, sie gelten als mit der Deckkraft vormultipliziert.
    data[i + 3] = alpha;
    if (alpha > 60) {
      final x = (i ~/ 4) % image.width, y = (i ~/ 4) ~/ image.width;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    Uint8List.fromList(data),
    image.width,
    image.height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return (
    await done.future,
    ui.Rect.fromLTRB(left - 6, top - 6, right + 7, bottom + 7),
  );
}

/// Windows-Symbol mit allen üblichen Größen. Eine einzelne große Fassung
/// würde Windows in der Taskleiste selbst grob verkleinern.
Future<void> _writeIco(String path, (ui.Image, ui.Rect) logo) async {
  const sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256];
  final images = <Uint8List>[];
  for (final size in sizes) {
    final temp = '${Directory.systemTemp.path}/denns_$size.png';
    await _write(temp, logo, size, size, fill: 1, background: _dark);
    images.add(File(temp).readAsBytesSync());
    File(temp).deleteSync();
  }
  final head = ByteData(6 + 16 * sizes.length)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, sizes.length, Endian.little);
  var offset = head.lengthInBytes;
  for (final (i, size) in sizes.indexed) {
    final entry = 6 + 16 * i;
    head
      ..setUint8(entry, size % 256)
      ..setUint8(entry + 1, size % 256)
      ..setUint16(entry + 4, 1, Endian.little)
      ..setUint16(entry + 6, 32, Endian.little)
      ..setUint32(entry + 8, images[i].length, Endian.little)
      ..setUint32(entry + 12, offset, Endian.little);
    offset += images[i].length;
  }
  File(path).writeAsBytesSync([
    ...head.buffer.asUint8List(),
    for (final image in images) ...image,
  ]);
}

/// Zeichnet das Logo mittig, [fill] ist sein Anteil an Breite bzw. Höhe.
Future<void> _write(
  String path,
  (ui.Image, ui.Rect) logo,
  int width,
  int height, {
  required double fill,
  ui.Color? background,
}) async {
  final (image, box) = logo;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  if (background != null) {
    canvas.drawColor(background, ui.BlendMode.src);
  }
  final scale = [
    width * fill / box.width,
    height * fill / box.height,
  ].reduce((a, b) => a < b ? a : b);
  canvas.drawImageRect(
    image,
    box,
    ui.Rect.fromCenter(
      center: ui.Offset(width / 2, height / 2),
      width: box.width * scale,
      height: box.height * scale,
    ),
    // Mipmaps glätten auch starkes Verkleinern, bicubic würde flimmern.
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final result = await recorder.endRecording().toImage(width, height);
  final png = await result.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('Branding erzeugen', (tester) async {
    await tester.runAsync(() async {
      final logo = await _load();
      const out = 'assets/branding';
      // In der Oberfläche und auf der Homepage, ohne Hintergrund.
      await _write('$out/logo.png', logo, 512, 512, fill: 1);
      await _write('docs/logo.png', logo, 640, 640, fill: 1);
      // App-Icons.
      for (final size in [1024, 256]) {
        await _write(
          '$out/icon_$size.png',
          logo,
          size,
          size,
          fill: 0.94,
          background: _dark,
        );
      }
      // Adaptives Android-Icon: Der Launcher rückt es noch um 16 % ein.
      await _write('$out/icon_foreground.png', logo, 1024, 1024, fill: 0.94);
      await _writeIco('windows/runner/resources/app_icon.ico', logo);
      // Der TV-Launcher erwartet 320x180 Pixel in xhdpi.
      await _write(
        'android/app/src/main/res/drawable-xhdpi/tv_banner.png',
        logo,
        320,
        180,
        fill: 0.97,
        background: _dark,
      );
    });
  });
}
