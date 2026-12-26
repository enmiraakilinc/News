// "Aklımdasın" kalbi yollar; dakikada bir sınırını sunucu uygular.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/user_errors.dart';
import '../pair/couple_service.dart';
import '../wakeup/wakeup_service.dart';

// Ekrandan çıkıp dönünce de çift gönderim olmasın diye süren gönderimler burada tutulur.
final _sending = <String>{};

/// Adlar sunucudaki ve AppMessagingService'teki listeyle aynı olmalı.
const heartColors = {
  'red': ('❤️', 'Kırmızı'),
  'orange': ('🧡', 'Turuncu'),
  'yellow': ('💛', 'Sarı'),
  'green': ('💚', 'Yeşil'),
  'blue': ('💙', 'Mavi'),
  'purple': ('💜', 'Mor'),
  'black': ('🖤', 'Siyah'),
  'white': ('🤍', 'Beyaz'),
  'brown': ('🤎', 'Kahverengi'),
};

String _colorKey(String sourceKey) =>
    'heart_color_${CoupleService.uid}_$sourceKey';

Future<String> heartColor(String sourceKey) async {
  final saved = (await SharedPreferences.getInstance()).getString(
    _colorKey(sourceKey),
  );
  return heartColors.containsKey(saved) ? saved! : 'red';
}

/// Bu kişiye gönderilecek kalbin rengi.
class HeartColorTile extends StatefulWidget {
  final String sourceKey;
  const HeartColorTile({super.key, required this.sourceKey});
  @override
  State<HeartColorTile> createState() => _HeartColorTileState();
}

class _HeartColorTileState extends State<HeartColorTile> {
  String _color = 'red';

  @override
  void initState() {
    super.initState();
    heartColor(widget.sourceKey).then((value) {
      if (mounted) setState(() => _color = value);
    });
  }

  Future<void> _pick() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Kalp rengi'),
        children: [
          for (final entry in heartColors.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text('${entry.value.$1}  ${entry.value.$2}'),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await (await SharedPreferences.getInstance()).setString(
      _colorKey(widget.sourceKey),
      picked,
    );
    if (mounted) setState(() => _color = picked);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.favorite_border),
    title: const Text('Kalp rengi'),
    trailing: Text(
      heartColors[_color]!.$1,
      style: const TextStyle(fontSize: 20),
    ),
    onTap: _pick,
  );
}

Future<void> sendHeart(BuildContext context, String sourceKey) async {
  if (!_sending.add(sourceKey)) return;
  try {
    final message = await WakeupService.send(
      sourceKey,
      heart: true,
      color: await heartColor(sourceKey),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  } catch (error) {
    if (context.mounted) showUserError(context, error);
  } finally {
    _sending.remove(sourceKey);
  }
}
