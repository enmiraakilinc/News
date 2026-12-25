import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/account/admin_only.dart';

void main() {
  testWidgets('admin section shows only when the server says admin', (
    tester,
  ) async {
    final original = adminProbe;
    addTearDown(() => adminProbe = original);
    for (final admin in [false, true]) {
      adminProbe = () async => admin;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminOnly(key: ValueKey(admin), child: const Text('Panel')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Panel'), admin ? findsOneWidget : findsNothing);
    }
  });
}
