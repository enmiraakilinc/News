// Sesli mesaj ve kişisel notlar için ses kaydı alır.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/security/feature_access.dart';
import '../../core/security/microphone_session.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/utils/user_errors.dart';

/// Sohbet sesli mesajı veya kişisel not sesi için kayıt ekranı.
class AudioRecorderScreen extends StatefulWidget {
  final Future<void> Function(String path, String title) sendMessage;
  final String? screenTitle, confirmLabel;
  const AudioRecorderScreen({
    super.key,
    required this.sendMessage,
    this.screenTitle,
    this.confirmLabel,
  });

  @override
  State<AudioRecorderScreen> createState() => _AudioRecorderScreenState();
}

class _AudioRecorderScreenState extends State<AudioRecorderScreen> {
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  bool _recording = false;
  bool _recordingPaused = false;
  String? _draftPath;
  String? _recordingPath;
  bool _busy = false; // yükleme sırasında
  Duration _elapsed = Duration.zero;
  Timer? _timer;

  /// Ön dinlemedeki geçici kaydın dosya yolu.
  String? _playingKey;
  StreamSubscription? _completeSub;
  final List<StreamSubscription> _playbackSubs = [];
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playPaused = true;

  @override
  void initState() {
    super.initState();
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playPaused = true;
          _position = _duration;
        });
      }
    });
    _playbackSubs.add(
      _player.onPositionChanged.listen((value) {
        if (mounted) setState(() => _position = value);
      }),
    );
    _playbackSubs.add(
      _player.onDurationChanged.listen((value) {
        if (mounted) setState(() => _duration = value);
      }),
    );
    _playbackSubs.add(
      _player.onPlayerStateChanged.listen((value) {
        if (mounted) setState(() => _playPaused = value != PlayerState.playing);
      }),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _completeSub?.cancel();
    for (final subscription in _playbackSubs) {
      subscription.cancel();
    }
    final unsaved = _draftPath ?? _recordingPath;
    unawaited(_disposeAudio(unsaved));
    super.dispose();
  }

  Future<void> _disposeAudio(String? unsaved) async {
    try {
      await _recorder.dispose();
    } catch (_) {}
    await MicrophoneSession.stop('voice').catchError((_) {});
    try {
      await _player.dispose();
    } catch (_) {}
    if (unsaved != null) await _deleteFile(unsaved);
  }

  String _msg(Object e) => userError(e);

  // ── Kayıt ────────────────────────────────────────────────
  Future<void> _startRecording() async {
    if (_busy || _recording || _draftPath != null) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _stop();
      await FeatureAccess.require('microphone');
      if (!await _recorder.hasPermission()) {
        messenger.showSnackBar(
          const SnackBar(content: Text("Mikrofon izni gerekli.")),
        );
        return;
      }
      if (!mounted ||
          !await MicrophoneSession.ensureDrawerHidden(
            context,
            allowLegacy: true,
          )) {
        return;
      }
      final dir = await getApplicationDocumentsDirectory();
      if (!mounted) return;
      final path =
          '${dir.path}/ses_${DateTime.now().millisecondsSinceEpoch}.m4a';
      // Düşük bit hızı, sohbet mesajının aktarım boyutunu küçük tutar.
      await MicrophoneSession.start(
        'voice',
        onVoiceStop: () async {
          while (_busy && mounted) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          if (mounted && _recording) await _stopRecording();
        },
      );
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 22050,
          numChannels: 1,
        ),
        path: path,
      );
      _recordingPath = path;
      if (!mounted) {
        await _recorder.cancel();
        await MicrophoneSession.stop('voice');
        return;
      }
      setState(() {
        _recording = true;
        _recordingPaused = false;
        _elapsed = Duration.zero;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && !_recordingPaused) {
          setState(() => _elapsed += const Duration(seconds: 1));
        }
      });
    } catch (error) {
      await MicrophoneSession.stop('voice').catchError((_) {});
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(_msg(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopRecording() async {
    if (_busy || !_recording) return;
    setState(() => _busy = true);
    try {
      _timer?.cancel();
      final path = await _recorder.stop();
      _recordingPath = null;
      if (!mounted) {
        if (path != null) await _deleteFile(path);
        return;
      }
      setState(() {
        _recording = false;
        _recordingPaused = false;
        _draftPath = path;
      });
      if (path == null) return;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_msg(error))));
      }
    } finally {
      await MicrophoneSession.stop('voice').catchError((_) {});
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveDraft() async {
    final path = _draftPath;
    if (_busy || path == null) return;
    setState(() => _busy = true);
    try {
      await _stop();
      if (!mounted) return;
      final title = await _askTitle(context);
      if (title == null || !mounted) return;
      final label = title.isEmpty ? 'Sesli mesaj' : title;
      await widget.sendMessage(path, label);
      await _deleteFile(path);
      _draftPath = null;
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_msg(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> _pauseRecording() async {
    if (_busy || !_recording) return;
    setState(() => _busy = true);
    try {
      if (_recordingPaused) {
        await _recorder.resume();
      } else {
        await _recorder.pause();
      }
      if (mounted) setState(() => _recordingPaused = !_recordingPaused);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_msg(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discardDraft({bool restart = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _stop();
      if (_recording) await _recorder.cancel();
      await MicrophoneSession.stop('voice');
      _timer?.cancel();
      final path = _draftPath ?? _recordingPath;
      if (path != null) await _deleteFile(path);
      if (!mounted) return;
      setState(() {
        _draftPath = null;
        _recordingPath = null;
        _recording = false;
        _recordingPaused = false;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (restart && mounted) await _startRecording();
  }

  Future<String?> _askTitle(BuildContext context) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Ses kaydı başlığı"),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: "örn: Sana bir şarkı"),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("İptal"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text("Kaydet"),
          ),
        ],
      ),
    );
  }

  // ── Oynatma ──────────────────────────────────────────────
  Future<void> _stop() async {
    await _player.stop();
    if (mounted) {
      setState(() {
        _playingKey = null;
        _position = Duration.zero;
        _duration = Duration.zero;
        _playPaused = true;
      });
    }
  }

  Future<void> _playFile(String key, String filePath) async {
    if (_playingKey == key) {
      await _togglePlayback();
      return;
    }
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _playingKey = key;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    await _player.play(DeviceFileSource(filePath));
    if (mounted) setState(() => _playingKey = key);
  }

  Future<void> _togglePlayback() async {
    if (_playPaused) {
      if (_duration > Duration.zero && _position >= _duration) {
        await _player.seek(Duration.zero);
      }
      await _player.resume();
    } else {
      await _player.pause();
    }
  }

  Widget _timeline() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Slider(
        value: _position.inMilliseconds.toDouble().clamp(
          0,
          _duration.inMilliseconds.toDouble().clamp(1, double.infinity),
        ),
        max: _duration.inMilliseconds.toDouble().clamp(1, double.infinity),
        onChanged: _duration == Duration.zero
            ? null
            : (value) {
                final position = Duration(milliseconds: value.round());
                setState(() => _position = position);
                unawaited(_player.seek(position));
              },
      ),
      Text(
        '${_fmt(_position)} / ${_fmt(_duration)}',
        style: const TextStyle(fontSize: 11),
      ),
    ],
  );

  String _fmt(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  // ── Yapı ─────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.screenTitle ?? 'Sesli mesaj')),
      floatingActionButton: _draftPath != null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: _recording ? Colors.red : null,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(_recording ? Icons.stop : Icons.mic),
              label: Text(
                _busy
                    ? "Yükleniyor…"
                    : _recording
                    ? "Bitir  ${_fmt(_elapsed)}"
                    : "Kaydet",
              ),
              onPressed: _busy
                  ? null
                  : (_recording ? _stopRecording : _startRecording),
            ),
      bottomNavigationBar: !_recording && _draftPath == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_recording) ...[
                      Text(
                        _recordingPaused
                            ? 'Kayıt duraklatıldı'
                            : 'Kayıt sürüyor',
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: _busy ? null : _pauseRecording,
                            icon: Icon(
                              _recordingPaused ? Icons.mic : Icons.pause,
                            ),
                            label: Text(
                              _recordingPaused
                                  ? 'Kayda devam et'
                                  : 'Kaydı duraklat',
                            ),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _discardDraft(restart: true),
                            child: const Text('Yeniden çek'),
                          ),
                        ],
                      ),
                    ] else ...[
                      Text(
                        widget.confirmLabel == null
                            ? 'Göndermeden önce kaydını dinleyebilirsin.'
                            : 'Kaydetmeden önce kaydını dinleyebilirsin.',
                      ),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _playFile('draft', _draftPath!),
                        icon: Icon(
                          _playingKey == 'draft' && !_playPaused
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                        label: Text(
                          _playingKey == 'draft' && !_playPaused
                              ? 'Dinlemeyi duraklat'
                              : 'Ön dinleme',
                        ),
                      ),
                      if (_playingKey == 'draft') _timeline(),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _busy ? null : () => _discardDraft(),
                            child: const Text('Vazgeç'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _discardDraft(restart: true),
                            child: const Text('Yeniden çek'),
                          ),
                          FilledButton(
                            onPressed: _busy ? null : _saveDraft,
                            child: Text(
                              _busy
                                  ? 'Bekleniyor…'
                                  : (widget.confirmLabel ?? 'Onayla ve gönder'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.confirmLabel == null
                ? 'Kaydet düğmesine bas. Kaydı bitirdikten sonra dinleyip onaylayarak gönderebilirsin.'
                : 'Kaydet düğmesine bas. Kaydı bitirdikten sonra dinleyip onaylayarak notlarına ekleyebilirsin.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
