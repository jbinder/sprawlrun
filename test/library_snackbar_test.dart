import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/theme/cyber_palette.dart';
import 'package:sprawl_run/theme/cyber_theme.dart';
import 'package:sprawl_run/widgets/library_list.dart';

/// The notice after an import, which carries a button to where the item is
/// chosen. It floats over the bottom of the screen, where a briefing has its
/// start button, so it has to go by itself.
void main() {
  Future<void> import(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildCyberTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => sayOnLibrary(
                context,
                'Imported',
                action: openAction(context, 'OPEN', (_) => const Scaffold(body: Text('OPS'))),
              ),
              child: const Text('import'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('import'));
    await tester.pumpAndSettle();
    expect(find.text('Imported'), findsOneWidget);
  }

  testWidgets('goes by itself, button or not', (tester) async {
    await import(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Imported'), findsNothing);
  });

  testWidgets('goes when its button opens the next screen', (tester) async {
    await import(tester);
    final label = tester.renderObject<RenderParagraph>(find.text('OPEN'));
    expect(label.text.style?.color, Cy.cyan);
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.text('OPS'), findsOneWidget);
    expect(find.text('Imported'), findsNothing);
  });

  testWidgets('its button still works once the screen it came from is closed', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildCyberTheme(),
        home: Scaffold(
          body: Builder(
            builder: (home) => TextButton(
              onPressed: () => Navigator.of(home).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Builder(
                      builder: (rig) => TextButton(
                        onPressed: () {
                          sayOnLibrary(
                            rig,
                            'Imported',
                            action: openAction(rig, 'OPEN', (_) => const Scaffold(body: Text('OPS'))),
                          );
                          Navigator.of(rig).pop();
                        },
                        child: const Text('import'),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('rig'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('rig'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('import'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('OPS'), findsOneWidget);
    expect(find.text('Imported'), findsNothing);
  });
}
