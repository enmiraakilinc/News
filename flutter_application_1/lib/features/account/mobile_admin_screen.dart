// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../wakeup/wakeup_service.dart';

class MobileAdminScreen extends StatefulWidget {
  const MobileAdminScreen({super.key});

  @override
  State<MobileAdminScreen> createState() => _MobileAdminScreenState();
}

class _MobileAdminScreenState extends State<MobileAdminScreen> {
  bool _busy = false;
  String _result = 'Yönetim bilgisi henüz yüklenmedi.';
  String? _activeRelease;
  String _section = 'rows';
  List<Map<String, dynamic>> _records = [];

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String? method,
    Map<String, dynamic>? body,
  }) async {
    final endpoint = WakeupService.backendEndpoint();
    final user = FirebaseAuth.instance.currentUser;
    if (endpoint == null || user == null) {
      throw Exception('Sunucu adresi veya oturum bulunamadı.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw Exception('Oturum doğrulama anahtarı alınamadı.');
    }
    final uri = Uri.parse('$endpoint/mobile-admin/$path');
    final headers = {
      'Authorization': 'Bearer $token',
      if (method == 'POST') 'Content-Type': 'application/json',
    };
    final Future<http.Response> request = method == 'POST'
        ? http.post(uri, headers: headers, body: jsonEncode(body ?? const {}))
        : http.get(uri, headers: headers);
    final response = await request.timeout(const Duration(seconds: 20));
    dynamic value;
    try {
      value = jsonDecode(response.body);
    } on FormatException {
      throw Exception('Sunucu geçersiz yanıt verdi (${response.statusCode}).');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = value is Map ? value['error'] : null;
      final message = value is Map
          ? value['message'] ?? (error is Map ? error['message'] : null)
          : null;
      throw Exception(message is String ? message : 'İstek reddedildi.');
    }
    if (value is! Map) throw Exception('Sunucu yanıt biçimi tanınmadı.');
    return Map<String, dynamic>.from(value);
  }

  void _showData(Map<String, dynamic> data, {required String key}) {
    if (!mounted) return;
    final rows = data[key];
    setState(() {
      _section = key;
      _records = rows is List
          ? rows.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : [];
      _activeRelease = data['active']?.toString();
      _result = _records.isEmpty
          ? 'Sunucuda gösterilecek kayıt bulunamadı.'
          : '';
    });
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final data = await _request('releases');
      _showData(data, key: 'releases');
    } catch (error) {
      if (mounted) {
        setState(() {
          _records = [];
          _result = 'Yönetim bilgisi alınamadı: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rollback() async {
    final name = TextEditingController();
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sürüm geri al'),
        content: TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Sürüm adı'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Geri al'),
          ),
        ],
      ),
    );
    if (approved != true || name.text.trim().isEmpty) {
      name.dispose();
      return;
    }
    if (!mounted) {
      name.dispose();
      return;
    }
    setState(() => _busy = true);
    try {
      final data = await _request(
        'rollback',
        method: 'POST',
        body: {'name': name.text.trim()},
      );
      if (!mounted) return;
      setState(() {
        _activeRelease = data['name']?.toString();
        _result = 'Etkin sürüm: ${_activeRelease ?? name.text.trim()}';
      });
    } catch (error) {
      if (mounted) setState(() => _result = 'Geri alma başarısız: $error');
    } finally {
      name.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLogs() async {
    setState(() => _busy = true);
    try {
      final data = await _request('logs');
      _showData(data, key: 'rows');
    } catch (error) {
      if (mounted) {
        setState(() {
          _records = [];
          _result = 'Yönetim kayıtları alınamadı: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadPasswordResetLogs() async {
    setState(() => _busy = true);
    try {
      final data = await _request('password-reset-logs');
      _showData(data, key: 'rows');
      if (mounted) setState(() => _section = 'password-reset-logs');
    } catch (error) {
      if (mounted) {
        setState(() {
          _records = [];
          _section = 'password-reset-logs';
          _result = 'Şifre sıfırlama kayıtları alınamadı: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount(Map<String, dynamic> row) async {
    final uid = row['uid'];
    if (uid is! String || uid.isEmpty) return;
    final confirmation = TextEditingController();
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hesabı kalıcı sil'),
        content: TextField(
          controller: confirmation,
          decoration: InputDecoration(labelText: 'Onaylamak için $uid yaz'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, confirmation.text.trim() == uid),
            child: const Text('Kalıcı sil'),
          ),
        ],
      ),
    );
    final valid = approved == true && confirmation.text.trim() == uid;
    confirmation.dispose();
    if (!valid || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await _request(
        'accounts/delete',
        method: 'POST',
        body: {'uid': uid},
      );
      if (!mounted) return;
      setState(() {
        _records = [];
        _section = 'rows';
        _result = 'Hesap silindi: ${result['removed']}';
      });
      await _loadLogs();
    } catch (error) {
      if (mounted) setState(() => _result = 'Hesap silinemedi: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateVersion(String name) async {
    setState(() => _busy = true);
    try {
      final data = await _request(
        'rollback',
        method: 'POST',
        body: {'name': name},
      );
      if (!mounted) return;
      setState(() => _result = 'Etkin sürüm: ${data['name'] ?? name}');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _result = 'Sürüm etkinleştirilemedi: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _recordTitle(Map<String, dynamic> row) =>
      (row['username'] ?? row['name'] ?? row['email'] ?? row['uid'] ?? 'Kayıt')
          .toString();

  String _recordSubtitle(Map<String, dynamic> row) {
    final values = row.entries
        .where((entry) => !{'name', 'username'}.contains(entry.key))
        .map((entry) => '${entry.key}: ${entry.value}')
        .toList();
    if (row['uid'] is String) values.insert(0, 'UID: ${row['uid']}');
    if (row['displayName'] is String)
      values.insert(0, 'Profil adı: ${row['displayName']}');
    if (row['email'] is String) values.insert(0, 'E-posta: ${row['email']}');
    return values.join('\n');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Admin Paneli')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Kayıtlar ve sürüm bilgileri doğrudan uygulama sunucusundan alınır.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Sürümleri yenile'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _rollback,
              icon: const Icon(Icons.undo),
              label: const Text('Sürüm geri al'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _loadLogs,
              icon: const Icon(Icons.receipt_long),
              label: const Text('Kayıtlı hesaplar'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _loadPasswordResetLogs,
              icon: const Icon(Icons.password),
              label: const Text('Şifre talepleri'),
            ),
          ],
        ),
        if (_activeRelease != null) ...[
          const SizedBox(height: 12),
          Text('Etkin sürüm: $_activeRelease'),
        ],
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 16),
        if (_result.isNotEmpty) SelectableText(_result),
        for (final row in _records)
          Card(
            child: ListTile(
              leading: Icon(
                _section == 'releases'
                    ? Icons.system_update_alt
                    : _section == 'password-reset-logs'
                    ? Icons.password
                    : Icons.person_outline,
              ),
              title: Text(_recordTitle(row)),
              subtitle: SelectableText(_recordSubtitle(row)),
              isThreeLine: _recordSubtitle(row).contains('\n'),
              trailing:
                  _section == 'releases' &&
                      row['name'] is String &&
                      row['name'] != _activeRelease
                  ? TextButton(
                      onPressed: _busy
                          ? null
                          : () => _activateVersion(row['name'] as String),
                      child: const Text('Bu sürüme geç'),
                    )
                  : _section == 'rows' && row['uid'] is String
                  ? IconButton(
                      tooltip: 'Hesabı sil',
                      onPressed: _busy ? null : () => _deleteAccount(row),
                      icon: const Icon(Icons.delete_outline),
                    )
                  : null,
            ),
          ),
      ],
    ),
  );
}
