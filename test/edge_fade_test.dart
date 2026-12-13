import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/widgets/edge_fade.dart';

/// A long list used to stop dead at the edge of the screen, with nothing to say
/// there was more — the filter rails fade sideways, the lists did not.
void main() {
  Future<void> pumpList(WidgetTester tester, int rows, {bool reverse = false}) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: L.localizationsDelegates,
      scrollBehavior: const CyberScrollBehavior(),
      home: Scaffold(
        body: ListView(reverse: reverse, children: [for (var i = 0; i < rows; i++) SizedBox(height: 60, child: Text('row $i'))]),
      ),
    ),
  );

  EdgeFadeState fade(WidgetTester tester) => tester.state<EdgeFadeState>(find.byType(EdgeFade));

  testWidgets('a long list fades only the edge that still hides rows', (tester) async {
    await pumpList(tester, 60);
    await tester.pump();
    expect(fade(tester).moreAbove, isFalse, reason: 'nothing above the first row');
    expect(fade(tester).moreBelow, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(fade(tester).moreAbove, isTrue);
    expect(fade(tester).moreBelow, isTrue, reason: 'mid-list: both edges hide rows');

    await tester.fling(find.byType(ListView), const Offset(0, -20000), 5000);
    await tester.pumpAndSettle();
    expect(fade(tester).moreAbove, isTrue);
    expect(fade(tester).moreBelow, isFalse, reason: 'at the end, the bottom clears');
  });

  testWidgets('a reversed list fades the edges it hides, starting from the bottom', (tester) async {
    await pumpList(tester, 60, reverse: true);
    await tester.pump();
    expect(fade(tester).moreBelow, isFalse, reason: 'it opens on its last row, at the bottom');
    expect(fade(tester).moreAbove, isTrue);

    await tester.fling(find.byType(ListView), const Offset(0, 20000), 5000);
    await tester.pumpAndSettle();
    expect(fade(tester).moreAbove, isFalse, reason: 'scrolled back to its first row, the top clears');
    expect(fade(tester).moreBelow, isTrue);
  });

  testWidgets('a list that fits is not faded at all', (tester) async {
    await pumpList(tester, 3);
    await tester.pump();
    expect(fade(tester).moreAbove, isFalse);
    expect(fade(tester).moreBelow, isFalse);
  });

  testWidgets('sideways scrolling is left to the filter rails', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L.localizationsDelegates,
        scrollBehavior: const CyberScrollBehavior(),
        home: Scaffold(
          body: ListView(
            scrollDirection: Axis.horizontal,
            children: [for (var i = 0; i < 30; i++) SizedBox(width: 80, child: Text('chip $i'))],
          ),
        ),
      ),
    );
    expect(find.byType(EdgeFade), findsNothing);
  });
}
