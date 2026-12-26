// Tam sayfa yetki seçimi. Yalnızca asıl yönetici açar; sunucu da yalnızca ondan kabul eder.
import 'package:flutter/material.dart';

import 'admin_screen.dart' show staffPermLabels, togglePerm;

const _panelSections = <(String, String, List<(String, String)>)>[
  (
    'Şikâyetler',
    'Kendisinin veya senin olduğun şikâyetleri göremez.',
    [('panel.reports.view', 'Görmek'), ('panel.reports.manage', 'Kapatmak')],
  ),
  (
    'Engellenen hesaplar',
    'Seni ve başka yetkilileri engelleyemez.',
    [('panel.bans.view', 'Görmek'), ('panel.bans.manage', 'Engellemek, engeli kaldırmak')],
  ),
  (
    'Kayıtlı hesaplar',
    'E-posta adresleri gösterilmez.',
    [('panel.accounts.view', 'Görmek')],
  ),
  (
    'Şifre sıfırlama talepleri',
    'Geçici şifreyi yalnızca sen üretirsin.',
    [('panel.resets.view', 'Görmek'), ('panel.resets.manage', 'Reddetmek, silmek')],
  ),
  (
    'Sürümler',
    'Sürüm etkinleştirmeyi yalnızca sen yaparsın.',
    [('panel.releases.view', 'Görmek')],
  ),
];

/// Kaydet denirse seçilen yetkiler, geri dönülürse null.
class GrantPage extends StatefulWidget {
  final String name;
  final Set<String> initial;
  const GrantPage({super.key, required this.name, required this.initial});
  @override
  State<GrantPage> createState() => _GrantPageState();
}

class _GrantPageState extends State<GrantPage> {
  late var _chosen = {...widget.initial};

  Widget _switch(String perm, String label) => SwitchListTile(
    title: Text(label),
    value: _chosen.contains(perm),
    onChanged: (on) =>
        setState(() => _chosen = togglePerm(_chosen, perm, on)),
  );

  Widget _card(String title, String? note, List<Widget> children) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(note, style: theme.textTheme.bodySmall),
            ),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Yetkilendir')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(widget.name, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        const Text(
          'Yalnızca açtıkların verilir. Bu kişi kimseye yetki veremez, senin '
          'yetkini ve kritik ayarları değiştiremez.',
        ),
        const SizedBox(height: 16),
        _card('Uygulama içi yetkiler', null, [
          for (final entry in staffPermLabels.entries)
            _switch(entry.key, entry.value),
        ]),
        _card('Web yönetim paneli', 'Bu kapalıysa panel düğmesi görünmez.', [
          _switch('webPanel', 'Web yönetim paneline giriş'),
        ]),
        if (_chosen.contains('webPanel'))
          for (final (title, note, perms) in _panelSections)
            _card('Panel: $title', note, [
              for (final (perm, label) in perms) _switch(perm, label),
            ]),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: () => Navigator.pop(context, _chosen.toList()),
          child: const Text('Kaydet'),
        ),
      ),
    ),
  );
}
