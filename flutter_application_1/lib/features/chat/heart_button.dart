// "Aklımdasın" kalbi yollar; dakikada bir sınırını sunucu uygular.
import 'package:flutter/material.dart';

import '../../core/utils/user_errors.dart';
import '../wakeup/wakeup_service.dart';

// Ekrandan çıkıp dönünce de çift gönderim olmasın diye süren gönderimler burada tutulur.
final _sending = <String>{};

Future<void> sendHeart(BuildContext context, String sourceKey) async {
  if (!_sending.add(sourceKey)) return;
  try {
    final message = await WakeupService.send(sourceKey, heart: true);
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
