// Erzeugt die Symbole für Homepage und README im Stil der kleinen Kacheln der
// App. Aufruf: flutter test tool/make_site_icons_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _cyan = [Color(0xFF22D3EE), Color(0xFF3B82F6)];
const _pink = [Color(0xFFEC4899), Color(0xFF8B5CF6)];
const _green = [Color(0xFF34D399), Color(0xFF0D9488)];
const _amber = [Color(0xFFFBBF24), Color(0xFFF59E0B)];
const _indigo = [Color(0xFF818CF8), Color(0xFF6366F1)];
const _blue = [Color(0xFF60A5FA), Color(0xFF3B82F6)];
const _orange = [Color(0xFFFB923C), Color(0xFFEA580C)];
const _rose = [Color(0xFFFB7185), Color(0xFFE11D48)];

const _icons = <String, (IconData, List<Color>)>{
  'bilder': (Icons.image_rounded, _cyan),
  'funktionen': (Icons.auto_awesome_rounded, _pink),
  'download': (Icons.download_rounded, _indigo),
  'firetv': (Icons.tv_rounded, _amber),
  'hinweis': (Icons.info_rounded, _blue),
  'entwickler': (Icons.build_rounded, _green),
  'live': (Icons.live_tv_rounded, _cyan),
  'guide': (Icons.calendar_view_day_rounded, _amber),
  'filme': (Icons.movie_rounded, _pink),
  'dpad': (Icons.gamepad_rounded, _indigo),
  'multiview': (Icons.grid_view_rounded, _blue),
  'downloads': (Icons.download_rounded, _green),
  'aufnahmen': (Icons.fiber_manual_record_rounded, _rose),
  'nas': (Icons.dns_rounded, _indigo),
  'videos': (Icons.video_collection_rounded, _orange),
  'favoriten': (Icons.favorite_rounded, _rose),
  'profile': (Icons.person_rounded, _cyan),
  'sperre': (Icons.lock_rounded, _amber),
  'leicht': (Icons.bolt_rounded, _green),
  'sprache': (Icons.translate_rounded, _blue),
  'ueberall': (Icons.public_rounded, _pink),
  'handy': (Icons.smartphone_rounded, _blue),
  'windows': (Icons.desktop_windows_rounded, _cyan),
  'linux': (Icons.terminal_rounded, _amber),
  'neu': (Icons.article_rounded, _green),
  'fehler': (Icons.bug_report_rounded, _rose),
};

const _size = 96.0;

void main() {
  testWidgets('Symbole erzeugen', (tester) async {
    await tester.runAsync(() async {
      final home = Platform.environment['USERPROFILE']!.replaceAll(r'\', '/');
      final bytes = File(
        '$home/develop/flutter/bin/cache/artifacts/material_fonts/'
        'materialicons-regular.otf',
      ).readAsBytesSync();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();

      for (final MapEntry(:key, :value) in _icons.entries) {
        final (icon, colors) = value;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        const box = Rect.fromLTWH(0, 0, _size, _size);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(28)),
          Paint()
            ..shader = ui.Gradient.linear(box.topLeft, box.bottomRight, colors),
        );
        final painter = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: const TextStyle(
              fontFamily: 'MaterialIcons',
              fontSize: _size * 0.66,
              color: Colors.white,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          Offset((_size - painter.width) / 2, (_size - painter.height) / 2),
        );
        final image = await recorder.endRecording().toImage(96, 96);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('docs/icons/$key.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  });
}
