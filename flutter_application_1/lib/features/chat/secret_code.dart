// Gizli sohbet kodu: eslestirme ve belirleme/degistirme penceresi.
import 'package:flutter/material.dart';

import '../home/entry_screen.dart' show hashPin;
import 'chat_unread.dart';

/// Klavyelerin ekledigi bosluk ve gorunmez karakterleri atar, Arapca-Hint ve
/// tam genislik rakamlari duz rakama cevirir. Eski rakam kodlari da boyle
/// ozetlendigi icin calismaya devam eder.
String normalizeSecretCode(String value) => String.fromCharCodes(
  value.replaceAll(RegExp(r'[\s\u200B-\u200F\u2060\uFEFF]'), '').runes.map((r) {
    for (final zero in const [0x660, 0x6F0, 0xFF10]) {
      if (r >= zero && r <= zero + 9) return 0x30 + r - zero;
    }
    return r;
  }),
);

bool secretCodeMatches(String typed, String hash) {
  final value = normalizeSecretCode(typed);
  final parts = hash.split(':');
  return value.isNotEmpty &&
      parts.length == 3 &&
      hashPin(value, parts[1]) == hash;
}

/// Yeni kodu kaydeder; kod varsa once eskisi sorulur. Kaydedildiyse true.
Future<bool> changeSecretCode(BuildContext context) async {
  await ChatFlags.load();
  if (!context.mounted) return false;
  final code = await showDialog<String>(
    context: context,
    builder: (_) => _SecretCodeDialog(current: ChatFlags.codeHash),
  );
  if (code == null) return false;
  await ChatFlags.setCode(hashPin(code));
  return true;
}

class _SecretCodeDialog extends StatefulWidget {
  const _SecretCodeDialog({this.current});
  final String? current;
  @override
  State<_SecretCodeDialog> createState() => _SecretCodeDialogState();
}

class _SecretCodeDialogState extends State<_SecretCodeDialog> {
  final _old = TextEditingController();
  final _code = TextEditingController();
  final _again = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _code.dispose();
    _again.dispose();
    super.dispose();
  }

  void _save() {
    final code = normalizeSecretCode(_code.text);
    final current = widget.current;
    final error = current != null && !secretCodeMatches(_old.text, current)
        ? 'Eski kod yanlış.'
        : code.length < 4
        ? 'Kod en az 4 karakter olmalı.'
        : code != normalizeSecretCode(_again.text)
        ? 'İki yazım aynı değil.'
        : null;
    if (error == null) {
      Navigator.pop(context, code);
    } else {
      setState(() => _error = error);
    }
  }

  Widget _field(String key, String label, TextEditingController controller) =>
      TextField(
        key: Key(key),
        controller: controller,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: 32,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.current == null ? 'Gizli kod belirle' : 'Gizli kodu değiştir',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Harf, kelime, rakam veya karışık; en az 4 karakter. '
            'Unutursan gizli sohbetler açılamaz.',
          ),
          if (widget.current != null)
            _field('secret-code-old', 'Eski kod', _old),
          _field('secret-code-new', 'Yeni kod', _code),
          _field('secret-code-again', 'Yeni kod (tekrar)', _again),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      FilledButton(onPressed: _save, child: const Text('Kaydet')),
    ],
  );
}
