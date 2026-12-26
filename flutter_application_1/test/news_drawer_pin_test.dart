// Haber menusunde sabitleme: siralama, 3 siniri, kalicilik.
import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/news/news_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Drawer pins up to three items and keeps all of them', (
    tester,
  ) async {
    // Tum menu ogeleri ayni anda cizilsin.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'news_menu_pins': ['courses'],
    });
    final original = newsFetcher;
    addTearDown(() => newsFetcher = original);
    newsFetcher = () async => [];

    await tester.pumpWidget(
      MaterialApp(home: NewsScreen(onComment: (_) => false)),
    );
    await tester.pumpAndSettle();
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    Future<List<String>?> saved() async => (await SharedPreferences.getInstance())
        .getStringList('news_menu_pins');

    expect(top('Ders Notlarım'), lessThan(top('Güncellemeler')));

    await tester.longPress(find.text('Sudoku'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Güncellemeler'));
    await tester.pumpAndSettle();
    expect(await saved(), ['courses', 'sudoku', 'update']);

    await tester.longPress(find.text('Tema'));
    await tester.pumpAndSettle();
    expect(find.text('En fazla 3 öğe sabitlenebilir.'), findsOneWidget);
    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(await saved(), ['courses', 'sudoku', 'update']);

    await tester.longPress(find.text('Ders Notlarım'));
    await tester.pumpAndSettle();
    expect(await saved(), ['sudoku', 'update']);
    expect(top('Ders Notlarım'), greaterThan(top('Tema')));

    for (final title in [
      'Güncellemeler',
      'Tema',
      'Kendime Notlar',
      'Sudoku',
      '15 Taş Bulmacası',
      'Blok Bulmacası',
      'Ders Notlarım',
      'Haber ve hatırlatıcı ayarları',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
  });
}
