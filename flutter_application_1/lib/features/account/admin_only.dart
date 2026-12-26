// Yalnizca yoneticinin gorecegi bolumleri sarar.
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../wakeup/wakeup_service.dart';

typedef StaffAccess = ({bool admin, List<String> perms});

const StaffAccess _noAccess = (admin: false, perms: []);

Future<Map?> _me() async {
  final endpoint = await WakeupService.endpoint();
  final user = FirebaseAuth.instance.currentUser;
  final token = await user?.getIdToken();
  if (user == null || endpoint == null || token == null) return null;
  final response = await http
      .get(
        Uri.parse('$endpoint/account/me'),
        headers: {'Authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 8));
  if (response.statusCode != 200) return null;
  return jsonDecode(response.body) as Map;
}

/// Web paneline giris izni. Cevap yoksa "hayir" sayilir.
Future<bool> Function() panelProbe = () async {
  try {
    return (await _me())?['panel'] == true;
  } catch (_) {
    return false;
  }
};

/// Panele tek kullanimlik giris bileti. Yetki yoksa sunucu reddeder.
Future<String> Function() panelTicket = () async {
  final endpoint = await WakeupService.endpoint();
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  if (endpoint == null || token == null) {
    throw const FormatException('Sunucuya bağlanılamadı.');
  }
  final response = await http
      .post(
        Uri.parse('$endpoint/account/panel-ticket'),
        headers: {'Authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 8));
  if (response.statusCode != 200) {
    throw const FormatException('Panel açılamadı.');
  }
  return (jsonDecode(response.body) as Map)['ticket'] as String;
};

/// Bilgisayardan panele giris kodu (tek kullanimlik). Kod saklanmaz ve loglanmaz.
Future<String> Function() panelCode = () async {
  final endpoint = await WakeupService.endpoint();
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  if (endpoint == null || token == null) {
    throw const FormatException('Sunucuya bağlanılamadı.');
  }
  final response = await http
      .post(
        Uri.parse('$endpoint/account/panel-code'),
        headers: {'Authorization': 'Bearer $token'},
      )
      .timeout(const Duration(seconds: 8));
  if (response.statusCode != 200) {
    throw const FormatException('Kod alınamadı.');
  }
  return (jsonDecode(response.body) as Map)['code'] as String;
};

/// Kodu ve kopyalanabilir panel adresini gosterir.
Future<void> showPanelCode(
  BuildContext context, {
  required String code,
  required String address,
}) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: const Text('Bilgisayardan giriş kodu'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Bilgisayarda bu adresi aç:'),
        SelectableText(address),
        TextButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Adresi kopyala'),
          onPressed: () => Clipboard.setData(ClipboardData(text: address)),
        ),
        Text(
          code,
          style: const TextStyle(fontSize: 24, fontFamily: 'monospace'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Kod bir kez kullanılır ve 3 dakika geçerlidir. Kimseyle paylaşma.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Kapat'),
      ),
    ],
  ),
);

/// Kimin yonetici veya yetkili oldugunu sunucu soyler. Sunucuya ulasilamazsa
/// veya cevap yoksa "hayir" sayilir.
Future<StaffAccess> Function() staffProbe = () async {
  try {
    final data = await _me();
    if (data == null) return _noAccess;
    return (
      admin: data['admin'] == true,
      perms: [...?(data['perms'] as List?)?.whereType<String>()],
    );
  } catch (_) {
    return _noAccess;
  }
};

Future<bool> Function() adminProbe = () async => (await staffProbe()).admin;

/// Yalnizca web paneline giris izni olana gorunur.
class PanelOnly extends StatefulWidget {
  final Widget child;
  const PanelOnly({super.key, required this.child});
  @override
  State<PanelOnly> createState() => _PanelOnlyState();
}

class _PanelOnlyState extends State<PanelOnly> {
  late final Future<bool> _panel = panelProbe();
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _panel,
    builder: (_, snapshot) =>
        snapshot.data == true ? widget.child : const SizedBox.shrink(),
  );
}

class AdminOnly extends StatefulWidget {
  final Widget child;
  const AdminOnly({super.key, required this.child});
  @override
  State<AdminOnly> createState() => _AdminOnlyState();
}

class _AdminOnlyState extends State<AdminOnly> {
  late final Future<bool> _admin = adminProbe();
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _admin,
    builder: (_, snapshot) =>
        snapshot.data == true ? widget.child : const SizedBox.shrink(),
  );
}
