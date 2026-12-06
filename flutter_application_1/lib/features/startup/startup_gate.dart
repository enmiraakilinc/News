// İlk kareden sonra eklentilerin açılmasını bekler.
import 'dart:async';
import 'package:flutter/material.dart';

/// Draw a first frame before invoking plugins; never leave a blank window.
///
/// Baslatma (bildirim eklentisi) hata verir veya gecikirse kullaniciya hata
/// ekrani gosterilmez: uygulama acilir, baslatma arka planda sessizce yeniden
/// denenir. Bir kez basarili olan baslatma, uygulama yeniden kuruldugunda
/// (hesap degisimi) tekrar beklenmez.
class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.initialize,
    required this.child,
    this.timeout = const Duration(seconds: 8),
    this.retryDelay = const Duration(seconds: 5),
    this.maxRetries = 3,
  });
  final Future<void> Function() initialize;
  final Widget child;
  final Duration timeout;
  final Duration retryDelay;
  final int maxRetries;

  static final _completed = <Object>{};

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  late bool _ready = StartupGate._completed.contains(widget.initialize);
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    if (!_ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start(0));
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _start(int attempt) async {
    try {
      await widget.initialize().timeout(widget.timeout);
      StartupGate._completed.add(widget.initialize);
    } catch (error) {
      debugPrint('Startup initialization failed (attempt $attempt): $error');
      if (attempt < widget.maxRetries) {
        _retry = Timer(widget.retryDelay, () {
          if (mounted) unawaited(_start(attempt + 1));
        });
      }
    }
    if (mounted && !_ready) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    return const Scaffold(
      backgroundColor: Color(0xff171923),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white70),
            SizedBox(height: 20),
            Text('Yükleniyor…', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
    );
  }
}
