// Tek dokunuşla "aklımdasın" kalbi yollayan düğme.
import 'package:flutter/material.dart';

import '../../core/utils/user_errors.dart';
import '../wakeup/wakeup_service.dart';

class HeartButton extends StatefulWidget {
  const HeartButton({super.key, required this.sourceKey});
  final String sourceKey;
  @override
  State<HeartButton> createState() => _HeartButtonState();
}

class _HeartButtonState extends State<HeartButton> {
  bool _busy = false;

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final message = await WakeupService.send(widget.sourceKey, heart: true);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Aklımdasın',
    icon: const Icon(Icons.favorite_border),
    onPressed: _busy ? null : _send,
  );
}
