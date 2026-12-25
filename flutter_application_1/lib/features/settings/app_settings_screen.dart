// Uygulama ayarları ekranıdır.
import '../updates/update_check_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/notifications/incoming_call_settings.dart';
import '../storage/storage_monitor.dart';
import '../account/admin_only.dart';
import 'admin_screen.dart';
import '../../core/security/feature_access.dart';
import 'exit_reasons.dart';

class AppSettingsScreen extends StatelessWidget {
  /// Gizli alanin bildirim ayarlari ile gorunum ve guvenlik bolumleri.
  final Widget? notifications, extra;
  const AppSettingsScreen({super.key, this.notifications, this.extra});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      // "Son kapanma nedenleri" menuden gizli; basliga uzun basinca acilir.
      title: GestureDetector(
        key: const Key('settings-title'),
        onLongPress: () => showExitReasons(context),
        child: const Text('Ayarlar'),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const SettingsHeader('Bildirimler'),
        ?notifications,
        const NotificationsPanel(),
        ?extra,
        const Divider(height: 24),
        const SettingsHeader('Uygulama'),
        const StaffOnlyAdminEntry(),
        const AdminOnly(child: StorageStatusCard()),
        const UpdateCheckTile(),
        ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: const Text('İzinler'),
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => const AppPermissionsScreen()),
          ),
        ),
      ],
    ),
  );
}

class SettingsHeader extends StatelessWidget {
  const SettingsHeader(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.primary,
        letterSpacing: .8,
      ),
    ),
  );
}

class AppPermissionsScreen extends StatefulWidget {
  const AppPermissionsScreen({super.key});
  @override
  State<AppPermissionsScreen> createState() => _AppPermissionsScreenState();
}

class _AppPermissionsScreenState extends State<AppPermissionsScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('app/permissions');
  Map<String, dynamic>? _status;
  bool? _battery;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('status');
      if (mounted) setState(() => _status = status);
    } catch (_) {}
    try {
      final battery = await _channel.invokeMethod<bool>('batteryUnrestricted');
      if (mounted) setState(() => _battery = battery);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('İzinler')),
    body: ListView(
      children: [
        const FeatureAccessSwitches(),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'İzinler yalnızca ilgili özelliği kullandığında istenir.',
          ),
        ),
        for (final entry in const [
          ('camera', 'Kamera', ''),
          ('microphone', 'Mikrofon', 'Sesli not ve kabul ettiğin aramalar.'),
          (
            'notifications',
            'Bildirimler',
            'Açık sohbetler ve izin verdiğin uyandırmalar.',
          ),
          (
            'location',
            'Konum',
            'Yalnızca sen paylaşınca; canlı paylaşım arka planda da sürer.',
          ),
        ])
          ListTile(
            title: Text('Sistem izni: ${entry.$2}'),
            subtitle: entry.$3.isEmpty ? null : Text(entry.$3),
            trailing: Text(
              _status == null
                  ? '—'
                  : _status![entry.$1] == true
                  ? 'İzinli'
                  : 'İzin yok',
            ),
          ),
        ListTile(
          key: const Key('battery-unrestricted'),
          title: const Text('Pil kısıtlaması'),
          subtitle: const Text(
            'Kısıtlama kaldırılırsa mesaj bildirimi ve titreşim telefon uykudayken de gecikmeden gelir.',
          ),
          trailing: Text(
            _battery == null
                ? '—'
                : _battery!
                ? 'Kısıtlama yok'
                : 'Kaldır',
          ),
          onTap: _battery == false
              ? () async {
                  try {
                    await _channel.invokeMethod('requestBatteryUnrestricted');
                  } catch (_) {}
                }
              : null,
        ),
        const ListTile(
          title: Text('Fotoğraf seçimi'),
          subtitle: Text('Yalnızca seçtiğin fotoğraflar kullanılır.'),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton(
            onPressed: () async {
              try {
                await _channel.invokeMethod('settings');
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Telefon ayarlarından uygulamanın izinlerini açabilirsin.',
                      ),
                    ),
                  );
                }
              }
            },
            child: const Text('Telefonun uygulama ayarlarını aç'),
          ),
        ),
      ],
    ),
  );
}
