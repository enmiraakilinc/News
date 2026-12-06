// Ayar deposunun (FlutterSharedPreferences) bozulmamasini ve bozuksa onarilmasini
// denetler. Bozuk tek bir liste kaydi tum ayarlari okunamaz yapiyordu: PIN,
// sayac, bildirim anahtarlari, aramalar ve gizli kelime "izin kapali" hatasi
// veriyordu.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_application_1/app/app_shell.dart';
import 'package:flutter_application_1/core/utils/user_errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kotlin = 'android/app/src/main/kotlin/com/melek/stargaleri';
String _read(String name) => File('$_kotlin/$name').readAsStringSync();

void main() {
  test('native code never stores a set in the Flutter settings store', () {
    for (final file in Directory(_kotlin).listSync().whereType<File>()) {
      final text = file.readAsStringSync();
      if (!text.contains('putStringSet')) continue;
      // Kume yazan her yer kendi ayri dosyasini kullanmali.
      for (final line in text.split('\n')) {
        if (line.contains('putStringSet')) {
          expect(line.contains('flutter.'), isFalse, reason: file.path);
          expect(line.contains('preferences.edit()'), isFalse);
          expect(line.contains('editor.putStringSet'), isFalse);
        }
      }
    }
    expect(
      _read('AppMessagingService.kt'),
      isNot(contains('getStringSet(idsKey')),
    );
  });

  test('the settings store is repaired before Flutter starts', () {
    final main = _read('MainActivity.kt');
    final repair = main.indexOf('FlutterPrefsRepair.repair(this)');
    final start = main.indexOf('super.onCreate(savedInstanceState)');
    expect(repair, greaterThan(0));
    expect(repair, lessThan(start));
    final service = _read('AppMessagingService.kt');
    expect(
      service.indexOf('FlutterPrefsRepair.repair(this)'),
      lessThan(service.indexOf('super.onCreate()')),
    );
    final fix = _read('FlutterPrefsRepair.kt');
    expect(fix, contains(r'java.util.Collections\$SingletonList'));
    expect(fix, contains('kotlin.collections.EmptyList'));
    // Eklentinin Dart tarafinin okudugu JSON liste bicimi.
    expect(fix, contains(r'"$LIST_PREFIX!"'));
  });

  test('an unknown phone error is not reported as a permission problem', () {
    final text = userError(PlatformException(code: 'error', message: 'x'));
    expect(text, isNot(contains('izin')));
    expect(text, contains('tamamlanamadı'));
    expect(
      userError(
        PlatformException(code: 'camera_permission', message: 'camera denied'),
      ),
      contains('Kamera izni'),
    );
  });

  testWidgets('permission warnings offer a button to the settings page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app/permissions'),
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBlockingError(
                context,
                Exception('Mikrofon izni kapalı, ayarlardan izin verin.'),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Ayarlar'), findsOneWidget);
    await tester.tap(find.text('Ayarlar'));
    await tester.pump();
    expect(calls, ['settings']);
  });

  testWidgets('pages stay above the three-button navigation bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 800),
          padding: EdgeInsets.only(bottom: 48),
          viewPadding: EdgeInsets.only(bottom: 48),
        ),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: BottomSystemBarGuard(child: SizedBox.expand(key: Key('page'))),
        ),
      ),
    );
    final screen = tester.getRect(find.byType(BottomSystemBarGuard));
    expect(
      tester.getRect(find.byKey(const Key('page'))).bottom,
      screen.bottom - 48,
    );
  });
}
