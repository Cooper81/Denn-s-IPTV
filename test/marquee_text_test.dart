import 'package:denns_iptv/core/widgets/focus_card.dart';
import 'package:denns_iptv/core/widgets/highlight.dart';
import 'package:denns_iptv/core/widgets/marquee_text.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const long = 'Staffel 1 herunterladen und noch viel mehr Text dahinter';

  Widget app(Widget child, {bool still = false, bool always = true}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: MarqueeAlways(
            always: always,
            child: Scaffold(
              body: Center(child: SizedBox(width: 200, child: child)),
            ),
          ),
        ),
      );

  RenderMarquee box(WidgetTester tester) {
    RenderObject? object = tester.renderObject(find.byType(MarqueeText));
    while (object is! RenderMarquee) {
      RenderObject? inner;
      object!.visitChildren((child) => inner = child);
      object = inner;
    }
    return object;
  }

  testWidgets('Zu langer Text läuft durch und beginnt von vorn', (
    tester,
  ) async {
    await tester.pumpWidget(app(const MarqueeText(long)));
    expect(box(tester).size.width, 200);
    expect(box(tester).shift, 0);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(box(tester).shift, greaterThan(30));
    // Der Text selbst bleibt auffindbar.
    expect(find.text(long), findsOneWidget);
  });

  testWidgets('Passender Text steht still', (tester) async {
    await tester.pumpWidget(app(const MarqueeText('ZDF')));
    await tester.pumpAndSettle();
    expect(box(tester).shift, 0);
  });

  testWidgets('Passt der Text in zwei Zeilen, bleibt er stehen', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const MarqueeText('Zwei kurze Zeilen', maxLines: 2)),
    );
    await tester.pumpAndSettle();
    expect(box(tester).shift, 0);
  });

  testWidgets('Ohne Bewegungen bleibt es bei den Auslassungspunkten', (
    tester,
  ) async {
    await tester.pumpWidget(app(const MarqueeText(long), still: true));
    await tester.pumpAndSettle();
    expect(box(tester).shift, 0);
  });

  testWidgets('Funktioniert auch in einem Dialog', (tester) async {
    await tester.pumpWidget(app(const AlertDialog(content: MarqueeText(long))));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fernseher und PC: läuft erst markiert oder unter dem Zeiger', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    // Wie am Fernseher und am Computer: Die Markierung ist sichtbar.
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(
      app(
        FocusCard(
          focusNode: node,
          onTap: () {},
          child: const MarqueeText(long),
        ),
        always: false,
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(box(tester).shift, 0);

    node.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 3));
    expect(box(tester).shift, greaterThan(30));

    node.unfocus();
    await tester.pump();
    await tester.pump();
    expect(box(tester).shift, 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(FocusCard)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 3));
    expect(box(tester).shift, greaterThan(30));
  });
}
