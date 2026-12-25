import 'package:flutter/material.dart';
import 'package:flutter_application_1/features/news/news_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('News search filters the list and closes again', (tester) async {
    SharedPreferences.setMockInitialValues({});
    newsFetcher = () async => [];
    await tester.pumpWidget(MaterialApp(home: NewsScreen(onComment: (_) => false)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Haberlerde ara'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('news-search')), 'qzxqzx');
    await tester.pump();
    expect(find.text('Haber bulunamadı.'), findsOneWidget);
    await tester.tap(find.byTooltip('Aramayı kapat'));
    await tester.pump();
    expect(find.text('Haber bulunamadı.'), findsNothing);
  });
}
