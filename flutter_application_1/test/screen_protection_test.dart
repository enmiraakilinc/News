// Ekran goruntusu / ekran kaydi korumasinin bozulmadigini denetler.
// FLAG_SECURE pencere duzeyindedir: Flutter ekranlari ve tarayici (WebView)
// ayni pencerede cizildigi icin hepsini kapsar.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

const _kotlin = 'android/app/src/main/kotlin/com/melek/stargaleri';

String _read(String name) => File('$_kotlin/$name').readAsStringSync();

void main() {
  test('main window is protected at creation and on every resume', () {
    final main = _read('MainActivity.kt');
    final onCreate = RegExp(
      r'override fun onCreate\([^)]*\)\s*\{[^}]*FLAG_SECURE',
    );
    final onResume = RegExp(r'override fun onResume\(\)\s*\{[^}]*FLAG_SECURE');
    expect(onCreate.hasMatch(main), isTrue);
    expect(onResume.hasMatch(main), isTrue);
  });

  test('the "disable" call keeps protection on', () {
    final main = _read('MainActivity.kt');
    final disable = RegExp(r'"disable" -> \{[^}]*addFlags\([^)]*FLAG_SECURE');
    expect(disable.hasMatch(main), isTrue);
  });

  test('call and alarm screens are protected too', () {
    expect(_read('IncomingCallActivity.kt'), contains('FLAG_SECURE'));
    expect(_read('WakeAlarmActivity.kt'), contains('FLAG_SECURE'));
  });

  test('no native code removes the protection', () {
    for (final file in Directory(_kotlin).listSync().whereType<File>()) {
      final text = file.readAsStringSync();
      expect(text.contains('clearFlags'), isFalse, reason: file.path);
      expect(text.contains('FLAG_SECURE.inv()'), isFalse, reason: file.path);
    }
  });

  test('every activity in the manifest is a protected one', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final activities = RegExp(
      r'<activity[^>]*android:name="\.(\w+)"',
    ).allMatches(manifest).map((m) => m.group(1)!).toSet();
    expect(activities, {
      'MainActivity',
      'IncomingCallActivity',
      'WakeAlarmActivity',
      'DeepLinkActivity',
    });
    // Baglanti ara ekrani da korumali ve hicbir sey gostermeden kapanir.
    final link = File(
      'android/app/src/main/kotlin/com/melek/stargaleri/DeepLinkActivity.kt',
    ).readAsStringSync();
    expect(link, contains('FLAG_SECURE'));
    expect(link, contains('finish()'));
  });

  test('the in-app browser asks for protection on every page', () {
    final browser = File(
      'lib/core/widgets/in_app_browser.dart',
    ).readAsStringSync();
    expect(
      'SecureScreen.enable()'.allMatches(browser).length,
      greaterThanOrEqualTo(4),
    );
  });

  test('Dart code never asks to turn protection off', () {
    final secure = File(
      'lib/core/security/secure_screen.dart',
    ).readAsStringSync();
    expect(secure.contains("invokeMethod('disable')"), isFalse);
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      expect(
        text.contains('SecureScreen.disable('),
        isFalse,
        reason: file.path,
      );
      expect(text.contains('clearFlags'), isFalse, reason: file.path);
    }
  });

  test('photo, video and PDF viewers stay in the protected window', () {
    // Ayri pencere acan yollar (resim icinde resim, harici oynatici penceresi)
    // korumanin disina cikar; hicbiri kullanilmamali.
    for (final dir in ['lib', 'android/app/src/main']) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !RegExp(r'\.(dart|kt|xml)$').hasMatch(file.path)) {
          continue;
        }
        final text = file.readAsStringSync();
        expect(text.contains('enterPictureInPictureMode'), isFalse);
        expect(text.contains('TYPE_APPLICATION_OVERLAY'), isFalse);
      }
    }
    expect(
      File('lib/core/widgets/pdf_viewer_screen.dart').readAsStringSync(),
      contains('SecureScreen.enable()'),
    );
  });
}
