// Yalnizca yoneticinin gorecegi bolumleri sarar.
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../wakeup/wakeup_service.dart';

typedef StaffAccess = ({bool admin, List<String> perms});

const StaffAccess _noAccess = (admin: false, perms: []);

/// Kimin yonetici veya yetkili oldugunu sunucu soyler. Sunucuya ulasilamazsa
/// veya cevap yoksa "hayir" sayilir.
Future<StaffAccess> Function() staffProbe = () async {
  try {
    final endpoint = await WakeupService.endpoint();
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (user == null || endpoint == null || token == null) return _noAccess;
    final response = await http
        .get(
          Uri.parse('$endpoint/account/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return _noAccess;
    final data = jsonDecode(response.body) as Map;
    return (
      admin: data['admin'] == true,
      perms: [...?(data['perms'] as List?)?.whereType<String>()],
    );
  } catch (_) {
    return _noAccess;
  }
};

Future<bool> Function() adminProbe = () async => (await staffProbe()).admin;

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
