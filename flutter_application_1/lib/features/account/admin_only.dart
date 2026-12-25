// Yalnizca yoneticinin gorecegi bolumleri sarar.
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../wakeup/wakeup_service.dart';

/// Kimin yonetici oldugunu sunucu soyler. Sunucuya ulasilamazsa veya cevap
/// yoksa "hayir" sayilir.
Future<bool> Function() adminProbe = () async {
  try {
    final endpoint = await WakeupService.endpoint();
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (endpoint == null || token == null) return false;
    final response = await http
        .get(
          Uri.parse('$endpoint/account/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 8));
    return response.statusCode == 200 &&
        (jsonDecode(response.body) as Map)['admin'] == true;
  } catch (_) {
    return false;
  }
};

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
