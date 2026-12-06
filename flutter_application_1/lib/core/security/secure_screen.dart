import 'package:flutter/services.dart';

/// Android'de butun uygulama ekranlarini FLAG_SECURE ile korur: ekran goruntusu
/// ve ekran kaydi siyah cikar, son kullanilanlar onizlemesi gizlenir.
/// Koruma hicbir zaman kapanmaz; [disable] da korumayi yeniden uygular.
class SecureScreen {
  static const MethodChannel _ch = MethodChannel('app/secure_screen');

  static Future<void> enable() async {
    try {
      await _ch.invokeMethod('enable');
    } catch (_) {}
  }

  /// Eski cagrilar icin kalir; korumayi kapatmaz, yeniden acar.
  @Deprecated('Koruma kapatilamaz; enable() kullan.')
  static Future<void> disable() => enable();
}
