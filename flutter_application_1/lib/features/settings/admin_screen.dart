// Yönetim ekranı: kullanıcılar, yetkiler, şikâyetler ve engelleme.
// Buradaki gizlemeler yalnızca görünüm içindir; her işlemi sunucu ayrıca denetler.
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/widgets/above_menu.dart';
import '../account/admin_only.dart';
import '../account/ban_gate.dart' show banDurationLabel;
import '../chat/report_flow.dart' show reportReasons;
import '../wakeup/wakeup_service.dart';

const staffPermLabels = {
  'viewReports': 'Mesaj bildirimlerini görmek',
  'banUsers': 'Raporlara ceza vermek',
  'viewUsers': 'Kişiler listesini görmek',
  'viewGroups': 'Tüm grupları görmek',
  'viewGroupMembers': 'Grup üyelerini görmek',
  'timeoutGroup': 'Gruba timeout atmak',
};

/// Saat cinsinden süre; 0 kalıcı ban demektir.
const banDurations = {
  '1 saat': 1,
  '24 saat': 24,
  '7 gün': 168,
  'Kalıcı ban': 0,
};

/// Yetki seçildiğinde veya kaldırıldığında bağlı yetkileri de düzeltir.
Set<String> togglePerm(Set<String> current, String perm, bool on) {
  final next = {...current};
  if (on) {
    next.add(perm);
    if (perm == 'banUsers') next.add('viewReports');
    if (perm == 'viewGroupMembers' || perm == 'timeoutGroup') {
      next.add('viewGroups');
    }
  } else {
    next.remove(perm);
    if (perm == 'viewReports') next.remove('banUsers');
    if (perm == 'viewGroups') {
      next.removeAll(['viewGroupMembers', 'timeoutGroup']);
    }
  }
  return next;
}

/// `action` sunucudaki `/account/admin/<action>` adresidir; body yoksa okumadır.
Future<Map<String, dynamic>> Function(
  String action, [
  Map<String, Object?>? body,
])
adminApi = (action, [body]) async {
  final endpoint = await WakeupService.endpoint();
  final token = await FirebaseAuth.instance.currentUser?.getIdToken();
  if (endpoint == null || token == null) {
    throw const FormatException('Sunucuya bağlanılamadı.');
  }
  final uri = Uri.parse('$endpoint/account/admin/$action');
  final headers = {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };
  final response =
      await (body == null
              ? http.get(uri, headers: headers)
              : http.post(uri, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 20));
  final data = jsonDecode(response.body) as Map<String, dynamic>;
  if (response.statusCode != 200) {
    throw FormatException(
      (data['error'] as Map?)?['message'] as String? ?? 'İşlem yapılamadı.',
    );
  }
  return data;
};

String? Function() currentUid = () => FirebaseAuth.instance.currentUser?.uid;

String _errorText(Object? error) => error is FormatException
    ? error.message
    : 'İşlem yapılamadı. Bağlantını kontrol et.';

/// Ayarlardaki giriş satırı; yetkisi olmayan hiçbir şey görmez.
class StaffOnlyAdminEntry extends StatefulWidget {
  const StaffOnlyAdminEntry({super.key});
  @override
  State<StaffOnlyAdminEntry> createState() => _StaffOnlyAdminEntryState();
}

class _StaffOnlyAdminEntryState extends State<StaffOnlyAdminEntry> {
  late final Future<StaffAccess> _access = staffProbe();
  @override
  Widget build(BuildContext context) => FutureBuilder<StaffAccess>(
    future: _access,
    builder: (context, snapshot) {
      final access = snapshot.data;
      if (access == null || (!access.admin && access.perms.isEmpty)) {
        return const SizedBox.shrink();
      }
      return ListTile(
        leading: const Icon(Icons.admin_panel_settings_outlined),
        title: const Text('Yönetim'),
        subtitle: Text(
          access.admin ? 'Sen asıl yöneticisin' : 'Sana yetki verildi',
        ),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => AdminScreen(access: access)),
        ),
      );
    },
  );
}

class AdminScreen extends StatelessWidget {
  final StaffAccess access;
  const AdminScreen({super.key, required this.access});

  @override
  Widget build(BuildContext context) {
    bool can(String perm) => access.admin || access.perms.contains(perm);
    final tabs = [
      if (can('viewUsers')) ('Kullanıcılar', _UsersTab(access: access)),
      if (can('viewReports')) ('Şikâyetler', _ReportsTab(access: access)),
      if (can('viewGroups')) ('Gruplar', _GroupsTab(access: access)),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Yönetim'),
          bottom: TabBar(tabs: [for (final tab in tabs) Tab(text: tab.$1)]),
        ),
        body: TabBarView(children: [for (final tab in tabs) tab.$2]),
      ),
    );
  }
}

/// Listeyi sunucudan okur; her işlemden sonra yeniden yükler.
class _AdminList extends StatefulWidget {
  final String action;
  final Widget Function(
    BuildContext context,
    List<Map<String, dynamic>> rows,
    Future<void> Function(String action, Map<String, Object?> body) run,
  )
  builder;
  const _AdminList({required this.action, required this.builder});
  @override
  State<_AdminList> createState() => _AdminListState();
}

class _AdminListState extends State<_AdminList> {
  late Future<List<Map<String, dynamic>>> _rows = _load();

  Future<List<Map<String, dynamic>>> _load() async => [
    for (final row in (await adminApi(widget.action))['rows'] as List)
      Map<String, dynamic>.from(row as Map),
  ];

  Future<void> _run(String action, Map<String, Object?> body) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await adminApi(action, body);
      messenger.showSnackBar(const SnackBar(content: Text('Kaydedildi.')));
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(_errorText(error))));
    }
    if (!mounted) return;
    setState(() {
      _rows = _load();
    });
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _rows,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text(_errorText(snapshot.error)));
          }
          final rows = snapshot.data;
          if (rows == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return widget.builder(context, rows, _run);
        },
      );
}

String _name(Map<String, dynamic> user) =>
    (user['username'] ?? user['displayName'] ?? user['uid']) as String;

class _UsersTab extends StatefulWidget {
  final StaffAccess access;
  const _UsersTab({required this.access});
  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  var _query = '';

  @override
  Widget build(BuildContext context) => _AdminList(
    action: 'users',
    builder: (context, rows, run) {
      final shown = [
        for (final user in rows)
          if ('${user['username'] ?? ''} ${user['displayName'] ?? ''} '
                  '${user['email'] ?? ''}'
              .toLowerCase()
              .contains(_query))
            user,
      ];
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextFormField(
              initialValue: _query,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Kullanıcı ara',
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, index) =>
                  _user(context, shown[index], run),
            ),
          ),
        ],
      );
    },
  );

  Widget _user(
    BuildContext context,
    Map<String, dynamic> user,
    Future<void> Function(String, Map<String, Object?>) run,
  ) {
    final access = widget.access;
    final uid = user['uid'] as String;
    final banned = user['banned'] == true;
    final self = uid == currentUid();
    final canBan =
        !self &&
        user['founder'] != true &&
        (access.admin ||
            (access.perms.contains('banUsers') && user['staff'] != true));
    final photoHidden = user['photoHidden'] == true;
    return ListTile(
      title: Text(_name(user)),
      subtitle: Text(
        [
          if (user['email'] != null) user['email'],
          if (self) 'Sen',
          if (user['founder'] == true) 'Asıl yönetici',
          if (user['staff'] == true) 'Yetkili',
          if (banned) 'Engelli: ${user['banReason']}',
          if (banned)
            banDurationLabel(
              DateTime.tryParse('${user['banUntil'] ?? ''}')?.toLocal(),
            ),
          if (photoHidden) 'Profil fotoğrafı gizli',
        ].join(' · '),
      ),
      trailing: !canBan
          ? null
          : AboveMenuButton<String>(
              tooltip: 'İşlemler',
              onSelected: (choice) async {
                if (choice == 'ban') {
                  final ban = await askBanReason(context, _name(user));
                  if (ban != null) await run('ban', {'uid': uid, ...ban});
                } else if (choice == 'unban') {
                  await run('unban', {'uid': uid});
                } else if (choice == 'photo') {
                  await run('photo', {'uid': uid, 'hidden': !photoHidden});
                } else if (choice == 'groups') {
                  await run('group-remove', {'uid': uid});
                } else {
                  final perms = await _askPerms(context, user);
                  if (perms != null) {
                    await run('staff', {'uid': uid, 'perms': perms});
                  }
                }
              },
              itemBuilder: (_) => [
                // Asıl yöneticinin banını görevli değiştiremez.
                if (user['banLocked'] != true) ...[
                  const PopupMenuItem(value: 'ban', child: Text('Engelle')),
                  if (banned)
                    const PopupMenuItem(
                      value: 'unban',
                      child: Text('Engeli kaldır'),
                    ),
                ],
                PopupMenuItem(
                  value: 'photo',
                  child: Text(
                    photoHidden ? 'Fotoğrafı göster' : 'Fotoğrafı gizle',
                  ),
                ),
                const PopupMenuItem(
                  value: 'groups',
                  child: Text('Tüm gruplardan çıkar'),
                ),
                if (access.admin)
                  const PopupMenuItem(value: 'staff', child: Text('Yetkiler')),
              ],
            ),
    );
  }
}

Future<List<String>?> _askPerms(
  BuildContext context,
  Map<String, dynamic> user,
) {
  var chosen = {...?(user['perms'] as List?)?.cast<String>()};
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        scrollable: true,
        title: Text('${_name(user)} yetkileri'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in staffPermLabels.entries)
              CheckboxListTile(
                title: Text(entry.value),
                value: chosen.contains(entry.key),
                onChanged: (on) => setState(() {
                  chosen = togglePerm(chosen, entry.key, on == true);
                }),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, chosen.toList()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    ),
  );
}

/// Sebep ve süre seçtirir; sebep engellenen kişiye de gösterilir.
Future<Map<String, Object?>?> askBanReason(BuildContext context, String name) {
  String? reason;
  int? hours;
  var note = '';
  return showDialog<Map<String, Object?>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        scrollable: true,
        title: Text('$name engellensin mi?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sebep ve açıklama engellenen kişiye de görünür.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final option in banDurations.entries)
                  ChoiceChip(
                    label: Text(option.key),
                    selected: hours == option.value,
                    onSelected: (_) => setState(() => hours = option.value),
                  ),
              ],
            ),
            const Divider(),
            Wrap(
              spacing: 8,
              children: [
                for (final option in reportReasons)
                  ChoiceChip(
                    label: Text(option),
                    selected: reason == option,
                    onSelected: (_) => setState(() => reason = option),
                  ),
              ],
            ),
            TextField(
              // Sebep başlığıyla birlikte sunucudaki 200 sınırını aşmasın.
              maxLength: 150,
              onChanged: (value) => note = value,
              decoration: const InputDecoration(
                labelText: 'Açıklama (isteğe bağlı)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: reason == null || hours == null
                ? null
                : () => Navigator.pop(ctx, <String, Object?>{
                    'reason': note.trim().isEmpty
                        ? reason
                        : '$reason: ${note.trim()}',
                    if (hours != 0) 'hours': hours,
                  }),
            child: const Text('Engelle'),
          ),
        ],
      ),
    ),
  );
}

class _GroupsTab extends StatelessWidget {
  final StaffAccess access;
  const _GroupsTab({required this.access});

  @override
  Widget build(BuildContext context) => _AdminList(
    action: 'groups',
    builder: (context, rows, run) {
      if (rows.isEmpty) return const Center(child: Text('Henüz grup yok.'));
      final canTimeout = access.admin || access.perms.contains('timeoutGroup');
      return ListView.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final group = rows[index];
          final until = DateTime.tryParse('${group['until'] ?? ''}')?.toLocal();
          final title = '${group['title'] ?? ''}';
          return ExpansionTile(
            title: Text(title.isEmpty ? 'Grup' : title),
            subtitle: Text(
              '${group['count']} kişi${until == null ? '' : ' · timeout'}',
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              if (canTimeout)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final option in banDurations.entries)
                      if (option.value != 0)
                        OutlinedButton(
                          onPressed: () => run('group-timeout', {
                            'chatId': group['id'],
                            'hours': option.value,
                          }),
                          child: Text(option.key),
                        ),
                    TextButton(
                      onPressed: () => run('group-timeout', {
                        'chatId': group['id'],
                        'hours': 0,
                      }),
                      child: const Text('Timeout kaldır'),
                    ),
                  ],
                ),
              for (final member in (group['members'] as List? ?? []).cast<Map>())
                Text('${member['name']}'),
            ],
          );
        },
      );
    },
  );
}

/// Kişi ayrıntısındaki düğme: yalnızca asıl yönetici görür. Sunucu da yetki
/// vermeyi yalnızca ondan kabul eder.
class GrantPermsTile extends StatefulWidget {
  final String userId;
  const GrantPermsTile({super.key, required this.userId});
  @override
  State<GrantPermsTile> createState() => _GrantPermsTileState();
}

class _GrantPermsTileState extends State<GrantPermsTile> {
  late final Future<StaffAccess> _access = staffProbe();

  Future<void> _grant() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final rows = (await adminApi('users'))['rows'] as List;
      final user = rows.cast<Map>().where((r) => r['uid'] == widget.userId);
      if (user.isEmpty) {
        throw const FormatException('Bu hesap listede yok.');
      }
      if (!mounted) return;
      final perms = await _askPerms(
        context,
        Map<String, dynamic>.from(user.first),
      );
      if (perms == null) return;
      await adminApi('staff', {'uid': widget.userId, 'perms': perms});
      messenger.showSnackBar(
        const SnackBar(content: Text('Yetki güncellendi.')),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(_errorText(error))));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<StaffAccess>(
    future: _access,
    builder: (context, snapshot) =>
        snapshot.data?.admin == true && widget.userId != currentUid()
        ? ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Yetkilendir'),
            onTap: _grant,
          )
        : const SizedBox.shrink(),
  );
}

class _ReportsTab extends StatelessWidget {
  final StaffAccess access;
  const _ReportsTab({required this.access});

  @override
  Widget build(BuildContext context) => _AdminList(
    action: 'reports',
    builder: (context, rows, run) {
      if (rows.isEmpty) return const Center(child: Text('Şikâyet yok.'));
      final canBan = access.admin || access.perms.contains('banUsers');
      return ListView.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final report = rows[index];
          final messages = report['messages'] as List;
          final targets = report['targets'] as List;
          final closed = report['closedAt'] != null;
          return ExpansionTile(
            title: Text(
              '${(report['reporter'] as Map)['name']} → '
              '${targets.map((t) => (t as Map)['name']).join(', ')}',
            ),
            subtitle: Text(
              '${report['reason']}\n${messages.length} mesaj görülüyor'
              '${closed ? ' · Kapatıldı' : ''}',
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              for (final message in messages.cast<Map>())
                Text('${message['name']}: ${message['text']}'),
              Wrap(
                spacing: 8,
                children: [
                  if (canBan)
                    for (final target in targets.cast<Map>())
                      OutlinedButton(
                        onPressed: () async {
                          final ban = await askBanReason(
                            context,
                            target['name'] as String,
                          );
                          if (ban != null) {
                            await run('ban', {
                              'uid': target['uid'] as String,
                              ...ban,
                            });
                          }
                        },
                        child: Text('Engelle: ${target['name']}'),
                      ),
                  if (canBan)
                    for (final target in targets.cast<Map>()) ...[
                      TextButton(
                        onPressed: () =>
                            run('unban', {'uid': target['uid'] as String}),
                        child: Text('Cezayı kaldır: ${target['name']}'),
                      ),
                      TextButton(
                        onPressed: () => run('photo', {
                          'uid': target['uid'] as String,
                          'hidden': true,
                        }),
                        child: Text('Fotoğrafı gizle: ${target['name']}'),
                      ),
                      // Birden çok hedef varsa sohbet gruptur.
                      if (targets.length > 1)
                        TextButton(
                          onPressed: () => run('group-remove', {
                            'uid': target['uid'] as String,
                            'chatId': report['chatId'],
                          }),
                          child: Text('Gruptan çıkar: ${target['name']}'),
                        ),
                    ],
                  if (!closed)
                    TextButton(
                      onPressed: () =>
                          run('reports/close', {'id': report['id']}),
                      child: const Text('Şikâyeti kapat'),
                    ),
                ],
              ),
            ],
          );
        },
      );
    },
  );
}
