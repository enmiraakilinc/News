// Arama bağlantısında kullanılacak STUN ve TURN sunucuları.
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../wakeup/wakeup_service.dart';

const _stun = <String, dynamic>{
  'urls': ['stun:stun.l.google.com:19302'],
};

/// Sunucu aktarım şifresi veremezse arama yalnızca STUN ile denenir.
Future<List<Map<String, dynamic>>> callIceServers({
  Future<http.Response> Function()? request,
}) async {
  try {
    final response = await (request ?? _fromServer)().timeout(
      const Duration(seconds: 4),
    );
    if (response.statusCode != 200) return [_stun];
    final list = (jsonDecode(response.body) as Map)['iceServers'] as List;
    return [_stun, for (final item in list) Map<String, dynamic>.from(item)];
  } catch (error) {
    debugPrint('TURN bilgisi alinamadi: $error');
    return [_stun];
  }
}

Future<http.Response> _fromServer() async {
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  return http.get(
    Uri.parse('${WakeupService.backendEndpoint()}/turn'),
    headers: {'Authorization': 'Bearer $token'},
  );
}
