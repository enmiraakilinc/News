// Açılır menünün düğmenin hemen üstünde açıldığını sınar.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/widgets/above_menu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(WidgetTester tester, Alignment alignment) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: alignment,
            child: AboveMenuButton<int>(
              tooltip: 'Menü',
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1, child: Text('Bir')),
                PopupMenuItem(value: 2, child: Text('İki')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Menü'));
    await tester.pumpAndSettle();
  }

  Rect item(WidgetTester tester, String text) =>
      tester.getRect(find.widgetWithText(PopupMenuItem<int>, text));

  testWidgets('Menu opens just above the button', (tester) async {
    await open(tester, Alignment.bottomLeft);
    final button = tester.getRect(find.byTooltip('Menü'));
    final bottom = item(tester, 'İki').bottom;
    expect(bottom, lessThanOrEqualTo(button.top));
    expect(button.top - bottom, lessThan(16));
  });

  testWidgets('Menu follows the button when the keyboard moves it', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await open(tester, Alignment.bottomRight);
    for (final keyboard in [300.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final button = tester.getRect(find.byTooltip('Menü'));
      final bottom = item(tester, 'İki').bottom;
      expect(bottom, lessThanOrEqualTo(button.top));
      expect(button.top - bottom, lessThan(16));
    }
  });

  testWidgets('Menu of a top button opens below without covering it', (
    tester,
  ) async {
    await open(tester, Alignment.topRight);
    final button = tester.getRect(find.byTooltip('Menü'));
    expect(item(tester, 'Bir').top, greaterThanOrEqualTo(button.bottom));
  });
}
