// Gelen arama bildiriminin ses ve görünüşünü tutar.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'notif_prefs.dart';
import '../../features/calls/call_background.dart';
import '../../features/calls/call_ringtone.dart';
import 'notification_permission.dart';

const kCallReminderEnabledKey = 'call_reminder_enabled';
const kCallReminderTextKey = 'call_reminder_text';
const kDefaultCallReminderText = 'Hatırlatıcı';

Future<bool> callReminderEnabled() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  return p.getBool(kCallReminderEnabledKey) ?? false;
}

Future<String> callReminderText() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  final value = (p.getString(kCallReminderTextKey) ?? '').trim();
  return value.isEmpty ? kDefaultCallReminderText : value;
}

Future<bool> incomingCallsEnabled({bool video = false}) async {
  final p = await SharedPreferences.getInstance();
  return p.getBool(
        video
            ? 'video_call_notifications_enabled'
            : 'voice_call_notifications_enabled',
      ) ??
      true;
}

Future<void> setAlarmOnlyPreferences() async {
  final p = await SharedPreferences.getInstance();
  // Public news preferences are independent from the private area's presets.
  final news = await contentNotificationEnabled(kNotifNews);
  await p.setBool('content_notification_news', news);
  for (final kind in [
    kNotifChats,
    ...kAllContentNotifs,
    kNotifUpdates,
    kNotifStorage,
    kNotifHeart,
  ]) {
    await p.setBool('content_notification_${kind.collection}', false);
  }
  await p.setBool(kChatNotificationsKey, false);
  await p.setBool(kPushBarKey, false);
  await p.setBool('notif_active', false);
  await p.setBool('call_notifications_enabled', false);
  await p.setBool('voice_call_notifications_enabled', false);
  await p.setBool('video_call_notifications_enabled', false);
  await p.setBool(kCallReminderEnabledKey, false);
  await p.setBool(kMorseVibrationKey, false);
  await p.setBool('alarm_notifications_enabled', true);
}

class NotificationPreferenceSwitch extends StatefulWidget {
  const NotificationPreferenceSwitch({
    super.key,
    required this.preference,
    required this.title,
    this.description = '',
  });
  final String preference, title, description;
  @override
  State<NotificationPreferenceSwitch> createState() =>
      _NotificationPreferenceSwitchState();
}

class _NotificationPreferenceSwitchState
    extends State<NotificationPreferenceSwitch> {
  bool? _enabled;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() => _enabled = p.getBool(widget.preference) ?? true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: Text(widget.title),
    subtitle: widget.description.isEmpty ? null : Text(widget.description),
    value: _enabled ?? false,
    onChanged: _enabled == null || _busy
        ? null
        : (value) async {
            setState(() => _busy = true);
            try {
              if (value) {
                if (!await ensureNotificationPermission(context)) return;
              }
              await (await SharedPreferences.getInstance()).setBool(
                widget.preference,
                value,
              );
              if (mounted) setState(() => _enabled = value);
              if (!value &&
                  widget.preference == 'alarm_notifications_enabled') {
                await const MethodChannel('app/wakeup').invokeMethod('stop');
              }
              final prefs = await SharedPreferences.getInstance();
              final callKeys = [
                'voice_call_notifications_enabled',
                'video_call_notifications_enabled',
              ];
              if (!value &&
                  callKeys.contains(widget.preference) &&
                  callKeys.every((key) => prefs.getBool(key) == false)) {
                await CallBackground.channel.invokeMethod('disableIncoming');
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Telefonun uygulama ayarlarından izinleri kontrol et.',
                    ),
                  ),
                );
              }
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
  );
}

class IncomingNotificationSettings extends StatelessWidget {
  const IncomingNotificationSettings({super.key});
  @override
  Widget build(BuildContext context) => const Column(
    children: [
      ExpansionTile(
        leading: Icon(Icons.phone_outlined),
        title: Text('Aramalar'),
        children: [
          CallReminderSetting(),
          NotificationPreferenceSwitch(
            preference: 'voice_call_notifications_enabled',
            title: 'Sesli arama bildirimleri',
          ),
          NotificationPreferenceSwitch(
            preference: 'video_call_notifications_enabled',
            title: 'Görüntülü arama bildirimleri',
          ),
          BackgroundCallSwitch(),
          ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Uygulama kapalıyken gelen aramalar'),
            subtitle: Text(
              'Normal arama olarak gelir. Zil ve titreşim telefonun o anki ses '
              'profiline uyar: sessizde çalmaz, titreşimde yalnızca titrer. '
              'Ayrıca hatırlatıcı veya uyandırma bildirimi gösterilmez.',
            ),
          ),
          CallNotificationTextSetting(),
          CallRingtoneSettings(),
          ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Arama ekranı görüntü koruması'),
            trailing: Icon(Icons.check_circle_outline),
          ),
        ],
      ),
      ExpansionTile(
        leading: Icon(Icons.alarm_outlined),
        title: Text('Alarm / uyandırma'),
        children: [
          NotificationPreferenceSwitch(
            preference: 'alarm_notifications_enabled',
            title: 'Uyandırma alarmları',
          ),
          WakeNotificationTextSetting(),
        ],
      ),
    ],
  );
}

class CallReminderSetting extends StatefulWidget {
  const CallReminderSetting({super.key});
  @override
  State<CallReminderSetting> createState() => _CallReminderSettingState();
}

class _CallReminderSettingState extends State<CallReminderSetting> {
  bool? _enabled;
  String _text = kDefaultCallReminderText;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await callReminderEnabled();
    final text = await callReminderText();
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _text = text;
      });
    }
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (value) {
        if (!mounted || !await ensureNotificationPermission(context)) return;
      }
      await (await SharedPreferences.getInstance()).setBool(
        kCallReminderEnabledKey,
        value,
      );
      if (mounted) setState(() => _enabled = value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Arama hatırlatıcısı kaydedilemedi. Yeniden dene.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    final saved = (p.getString(kCallReminderTextKey) ?? '').trim();
    final controller = TextEditingController(
      text: saved.isEmpty ? kDefaultCallReminderText : saved,
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arama hatırlatıcı yazısı'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Üstte görünecek yazı',
            hintText: kDefaultCallReminderText,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (save == true) {
      final value = controller.text.trim();
      final text = value.isEmpty ? kDefaultCallReminderText : value;
      await p.setString(kCallReminderTextKey, text);
      if (mounted) setState(() => _text = text);
    }
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SwitchListTile(
        title: const Text('Arama hatırlatıcısı'),
        subtitle: Text(
          'Gelen aramada üstte "$_text" yazsın. Varsayılan olarak kapalıdır; '
          'zil sesi ve titreşim telefonun o anki ses profiline uyar.',
        ),
        value: _enabled ?? false,
        onChanged: _enabled == null || _busy ? null : _toggle,
      ),
      ListTile(
        leading: const Icon(Icons.edit_notifications_outlined),
        title: const Text('Hatırlatıcı yazısı'),
        subtitle: Text(_text),
        onTap: _edit,
      ),
    ],
  );
}

class CallNotificationTextSetting extends StatefulWidget {
  const CallNotificationTextSetting({super.key});
  @override
  State<CallNotificationTextSetting> createState() =>
      _CallNotificationTextSettingState();
}

class _CallNotificationTextSettingState
    extends State<CallNotificationTextSetting> {
  Future<void> _edit() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    final title = TextEditingController(
      text: p.getString('incoming_call_title') ?? 'Gelen arama',
    );
    final body = TextEditingController(
      text: p.getString('incoming_call_body') ?? 'Yanıtlamak için dokun.',
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arama bildirimi yazısı'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Başlık'),
              ),
              TextField(
                controller: body,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Bildirim yazısı'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (save == true) {
      await p.setString(
        'incoming_call_title',
        title.text.trim().isEmpty ? 'Gelen arama' : title.text.trim(),
      );
      await p.setString(
        'incoming_call_body',
        body.text.trim().isEmpty ? 'Yanıtlamak için dokun.' : body.text.trim(),
      );
    }
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      title.dispose();
      body.dispose();
    });
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.edit_notifications_outlined),
    title: const Text('Arama bildirimi yazısı'),
    trailing: const Icon(Icons.chevron_right),
    onTap: _edit,
  );
}

const kWakeTitleKey = 'wakeup_notification_title';
const kWakeBodyKey = 'wakeup_notification_body';
const kDefaultWakeTitle = 'Hatırlatma';
const kDefaultWakeBody = 'Alarm ekranını açmak için dokun.';

/// Uyandirma alarminin bildirim cubugundaki yazisi (arama ve mesajdan ayri).
class WakeNotificationTextSetting extends StatelessWidget {
  const WakeNotificationTextSetting({super.key});

  Future<void> _edit(BuildContext context) async {
    final p = await SharedPreferences.getInstance();
    if (!context.mounted) return;
    final title = TextEditingController(
      text: p.getString(kWakeTitleKey) ?? kDefaultWakeTitle,
    );
    final body = TextEditingController(
      text: p.getString(kWakeBodyKey) ?? kDefaultWakeBody,
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Uyandırma bildirimi yazısı'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Başlık'),
              ),
              TextField(
                controller: body,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Bildirim yazısı'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (save == true) {
      await p.setString(
        kWakeTitleKey,
        title.text.trim().isEmpty ? kDefaultWakeTitle : title.text.trim(),
      );
      await p.setString(
        kWakeBodyKey,
        body.text.trim().isEmpty ? kDefaultWakeBody : body.text.trim(),
      );
    }
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      title.dispose();
      body.dispose();
    });
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.edit_notifications_outlined),
    title: const Text('Uyandırma bildirimi yazısı'),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _edit(context),
  );
}

class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({super.key});
  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  int _revision = 0;
  bool _busy = false;
  Future<void> _alarmOnly() async {
    setState(() => _busy = true);
    try {
      final allowed = await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      if (allowed == false) return;
      await setAlarmOnlyPreferences();
      for (final kind in [
        kNotifChats,
        ...kAllContentNotifs,
        kNotifNews,
        kNotifUpdates,
        kNotifStorage,
        kNotifHeart,
      ]) {
        await FlutterLocalNotificationsPlugin().cancel(kind.id);
      }
      await FlutterLocalNotificationsPlugin().cancel(888);
      await CallBackground.channel
          .invokeMethod('disableIncoming')
          .catchError((_) {});
      // Konu aboneliği arka planda tamamlanır; gecikmesi ayarı bozmaz.
      try {
        await FirebaseMessaging.instance
            .unsubscribeFromTopic('updates')
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    } catch (_) {
      /* Yerel ayarlar kaydedildi; kullanıcıya hata gösterilmez. */
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _revision++;
        });
      }
    }
  }

  // Tek dokunusla tum bildirimleri kapattigi icin once sorar; listenin en
  // ustunde yanlislikla basiliyordu, artik bolumun sonunda.
  Future<void> _confirmAlarmOnly() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yalnızca alarm bildirimleri'),
        content: const Text(
          'Mesaj, arama ve diğer içerik bildirimleri kapanır; yalnızca alarm '
          '/ uyandırma bildirimleri açık kalır. İstediğin zaman buradan '
          'tek tek yeniden açabilirsin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Uygula'),
          ),
        ],
      ),
    );
    if (ok == true) await _alarmOnly();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      KeyedSubtree(
        key: ValueKey(_revision),
        child: const Column(
          children: [
            ExpansionTile(
              leading: Icon(Icons.chat_bubble_outline),
              title: Text('Mesajlar'),
              children: [MessageNotificationSettings()],
            ),
            IncomingNotificationSettings(),
            // Ayri bir acilir bolum yerine dogrudan gorunur: guncelleme ve
            // depolama uyarilari tek dokunusla acilip kapatilir.
            ListTile(
              dense: true,
              leading: Icon(Icons.notifications_outlined),
              title: Text('Diğer bildirimler'),
            ),
            ContentNotificationSettings(),
          ],
        ),
      ),
      ListTile(
        leading: const Icon(Icons.alarm),
        title: const Text('Yalnızca alarm bildirimleri'),
        subtitle: const Text('Diğer tüm bildirimleri tek seferde kapatır.'),
        trailing: _busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        onTap: _busy ? null : _confirmAlarmOnly,
      ),
    ],
  );
}
