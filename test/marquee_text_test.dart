import 'package:denns_iptv/core/widgets/focus_card.dart';
import 'package:denns_iptv/core/widgets/marquee_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const long = 'DE: Ein sehr langer Sendername, der nicht in die Spalte passt';

  Widget app(String name, FocusNode node) => MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          SizedBox(
            width: 200,
            height: 60,
            child: FocusCard(
              focusNode: node,
              onTap: () {},
              child: MarqueeText(name),
            ),
          ),
        ],
      ),
    ),
  );

  double left(WidgetTester tester, String name) =>
      tester.getTopLeft(find.text(name)).dx;

  testWidgets('Langer Name läuft nur, solange er angewählt ist', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(app(long, node));
    final start = left(tester, long);
    await tester.pump(const Duration(seconds: 3));
    expect(left(tester, long), start);

    node.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final focused = left(tester, long);
    await tester.pump(const Duration(seconds: 3));
    expect(left(tester, long), lessThan(focused - 30));

    node.unfocus();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.text(long)).overflow,
      TextOverflow.ellipsis,
    );
  });

  testWidgets('Kurzer Name bleibt stehen', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(app('ZDF', node));
    node.requestFocus();
    await tester.pumpAndSettle();
    expect(find.text('ZDF'), findsOneWidget);
  });
}
