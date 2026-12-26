import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/account/admin_only.dart';
import 'package:flutter_application_1/features/settings/admin_screen.dart';

void main() {
  setUp(() {
    final api = adminApi, probe = staffProbe, uid = currentUid;
    addTearDown(() {
      adminApi = api;
      staffProbe = probe;
      currentUid = uid;
    });
    currentUid = () => 'me';
  });

  testWidgets('the entry is hidden from users without permission', (
    tester,
  ) async {
    for (final access in <StaffAccess>[
      (admin: false, perms: []),
      (admin: false, perms: ['viewReports']),
    ]) {
      staffProbe = () async => access;
      await tester.pumpWidget(
        MaterialApp(
          home: Material(child: StaffOnlyAdminEntry(key: UniqueKey())),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Yönetim'),
        access.perms.isEmpty ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('only the founder sees the grant button', (tester) async {
    for (final admin in [false, true]) {
      staffProbe = () async => (admin: admin, perms: ['banUsers']);
      await tester.pumpWidget(
        MaterialApp(
          home: Material(child: GrantPermsTile(key: UniqueKey(), userId: 'v')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yetkilendir'), admin ? findsOneWidget : findsNothing);
    }
  });

  test('panel sections depend on the entry permission', () {
    final chosen = togglePerm({'webPanel'}, 'panel.bans.manage', true);
    expect(chosen, {'webPanel', 'panel.bans.manage', 'panel.bans.view'});
    expect(togglePerm(chosen, 'panel.bans.view', false), {'webPanel'});
    expect(togglePerm(chosen, 'webPanel', false), isEmpty);
  });

  testWidgets('founder bans with a chosen reason; staff cannot grant', (
    tester,
  ) async {
    final sent = <(String, Map<String, Object?>)>[];
    adminApi = (action, [body]) async {
      if (body != null) sent.add((action, body));
      return {
        'rows': [
          {'uid': 'v', 'username': 'veli', 'banned': false, 'staff': false},
        ],
      };
    };
    await tester.pumpWidget(
      const MaterialApp(home: AdminScreen(access: (admin: true, perms: []))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('İşlemler'));
    await tester.pumpAndSettle();
    expect(find.text('Yetkiler'), findsOneWidget);
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('24 saat'));
    await tester.tap(find.text('Spam'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Engelle'));
    await tester.pumpAndSettle();
    expect(sent.single.$1, 'ban');
    expect(sent.single.$2, {'uid': 'v', 'reason': 'Spam', 'hours': 24});

    await tester.pumpWidget(
      MaterialApp(
        home: AdminScreen(
          key: UniqueKey(),
          access: (admin: false, perms: ['viewUsers', 'banUsers']),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('İşlemler'));
    await tester.pumpAndSettle();
    expect(find.text('Yetkiler'), findsNothing);
  });
}
