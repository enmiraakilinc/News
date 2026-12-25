// Sesli ve görüntülü aramanın ana akışıdır.
import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image_picker/image_picker.dart';
import '../chat/chat_service.dart';
import '../pair/couple_service.dart';
import '../contacts/contact_names.dart';
import 'call_background.dart';
import 'ice_servers.dart';
import 'call_controls.dart';
import 'call_audio.dart';
import 'call_ringtone.dart';
import 'call_state.dart';
import '../../core/security/feature_access.dart';
import '../../core/notifications/incoming_call_settings.dart';
import '../../core/security/secure_screen.dart';

class VoiceCalls {
  static final answerRequested = ValueNotifier<String?>(null);
  static bool active = false;
  static Future<void> Function()? cancelOutgoingForCollision;
  static CollectionReference<Map<String, dynamic>> get collection =>
      FirebaseFirestore.instance.collection('voiceCalls');
  static Future<bool> enabled() async {
    final ref = FirebaseFirestore.instance.doc('config/voice_calls');
    try {
      return (await ref
                  .get(const GetOptions(source: Source.server))
                  .timeout(const Duration(seconds: 8)))
              .data()?['enabled'] ==
          true;
    } catch (_) {
      try {
        return (await ref.get(
              const GetOptions(source: Source.cache),
            )).data()?['enabled'] ==
            true;
      } catch (_) {
        return false;
      }
    }
  }

  static Future<void> start(
    BuildContext context,
    String source,
    String name, {
    bool video = false,
  }) async {
    if (active) return;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await FeatureAccess.require('calls');
      await FeatureAccess.require('microphone');
      if (video) await FeatureAccess.require('camera');
      await CoupleService.ensureReady().timeout(const Duration(seconds: 12));
      if (!await enabled()) {
        throw Exception('Sesli arama bu sürüm için henüz etkinleştirilmedi.');
      }
      final parts = source.split('/');
      final data =
          (await FirebaseFirestore.instance
                  .collection(parts[0] == 'chat' ? 'chats' : 'couples')
                  .doc(parts[1])
                  .get()
                  .timeout(const Duration(seconds: 12)))
              .data();
      final members = List<String>.from(data?['members'] ?? []);
      if (members.length != 2 || !members.contains(CoupleService.uid)) {
        throw Exception('Yalnızca birebir sohbetlerde arayabilirsin.');
      }
      if (!context.mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${video ? 'Görüntülü' : 'Sesli'} arama başlatılsın mı?'),
          content: const Text(
            'Karşı taraf Ayarlar’dan uygulama kapalıyken arama almayı açabilir. '
            'Android, ekran kapalıyken mikrofon bağlantısını sürdürmek için '
            'sessiz bir devam eden arama bildirimi gösterebilir. Ses kaydı '
            'tutulmaz. Bağlantı için Google STUN sunucusuyla ağ adresi bilgisi '
            'paylaşılır; farklı ağlarda bağlantı kurulamayabilir.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ara'),
            ),
          ],
        ),
      );
      if (accepted != true || !context.mounted || active) return;
      active = true;
      try {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => VoiceCallScreen(
              reference: collection.doc(),
              source: source,
              peer: members.firstWhere((id) => id != CoupleService.uid),
              name: name,
              video: video,
            ),
          ),
        );
      } finally {
        active = false;
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(voiceCallFailureMessage(error, video: video))),
        );
      }
    }
  }
}

class VoiceCallInbox extends StatefulWidget {
  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  final Future<void> Function()? bootstrap;
  const VoiceCallInbox({
    super.key,
    required this.navigator,
    required this.child,
    this.bootstrap,
  });
  @override
  State<VoiceCallInbox> createState() => _VoiceCallInboxState();
}

class _VoiceCallInboxState extends State<VoiceCallInbox>
    with WidgetsBindingObserver {
  StreamSubscription<User?>? _auth;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _incoming;
  StreamSubscription<NativeCallEvent>? _native;
  final _seen = <String>{};
  bool _foreground = true;
  int _authGeneration = 0;
  bool _initializing = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  Future<void> _initialize() async {
    if (_initializing) return;
    _initializing = true;
    try {
      await (widget.bootstrap?.call() ?? CoupleService.ensureReady());
      if (!mounted) return;
      CallBackground.initialize();
      await _native?.cancel();
      _native = CallBackground.events.stream.listen((event) {
        if (event.method == 'answer') {
          _fromNotification(event.id).catchError((_) {});
        }
      });
      unawaited(CallBackground.restore().catchError((_) {}));
      final pending = await CallBackground.channel
          .invokeMethod<String>('consumePending')
          .catchError((_) => null);
      if (pending != null) _fromNotification(pending).catchError((_) {});
      _auth = FirebaseAuth.instance.authStateChanges().listen((user) async {
        final generation = ++_authGeneration;
        await _incoming?.cancel();
        _seen.clear();
        if (!mounted || user == null || generation != _authGeneration) return;
        _incoming = VoiceCalls.collection
            .where('callee', isEqualTo: user.uid)
            .snapshots()
            .listen((snapshot) {
              for (final doc in snapshot.docs) {
                _receive(doc, user.uid).catchError((_) {});
              }
            }, onError: (_) {});
      });
    } catch (_) {
    } finally {
      _initializing = false;
    }
  }

  void _showCollisionMessage() {
    final context = widget.navigator.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Aynı anda birbirinizi arıyorsunuz')),
    );
  }

  Future<void> _receive(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) async {
    if (!await FeatureAccess.enabled('calls') ||
        !await FeatureAccess.enabled('microphone') ||
        !mounted) {
      return;
    }
    final data = doc.data();
    if (data == null) return;
    if (!await incomingCallsEnabled(video: data['video'] == true)) return;
    final created = data['createdAt'];
    if (data['state'] != 'ringing' ||
        created is! Timestamp ||
        DateTime.now().difference(created.toDate()) > voiceCallRingDuration ||
        !_seen.add(doc.id)) {
      return;
    }
    if (_seen.length > 100) _seen.remove(_seen.first);
    final source = data['sourceKey'] as String;
    if (source.startsWith('couple/') &&
        (await CoupleService.coupleId() != source.split('/')[1] ||
            await CoupleService.secret() == null)) {
      return;
    }
    if (VoiceCalls.active) {
      final caller = data['caller'];
      if (caller is String && caller.compareTo(uid) < 0) {
        // UID sırası iki cihazda da aynı sonucu verir; küçük UID'nin araması kalır.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final cancelOutgoing = VoiceCalls.cancelOutgoingForCollision;
        if (cancelOutgoing == null) {
          _seen.remove(doc.id);
          return;
        }
        await cancelOutgoing();
        if (VoiceCalls.active) {
          _seen.remove(doc.id);
          return;
        }
      } else {
        try {
          await doc.reference.update({
            'state': 'ended',
            'endReason': 'call_ended',
            'endedAt': FieldValue.serverTimestamp(),
          });
          _showCollisionMessage();
        } catch (_) {
          _seen.remove(doc.id);
        }
        return;
      }
    }
    if (!mounted ||
        FirebaseAuth.instance.currentUser?.uid != uid ||
        VoiceCalls.active) {
      return;
    }
    final nav = widget.navigator.currentState;
    if (nav == null) {
      _seen.remove(doc.id);
      return;
    }
    VoiceCalls.active = true;
    try {
      await nav.push<void>(
        MaterialPageRoute(
          builder: (_) => VoiceCallScreen(
            reference: doc.reference,
            source: source,
            peer: data['caller'] as String,
            name: ContactNames.name(
              source.startsWith('couple/')
                  ? ContactNames.posniId
                  : source.split('/')[1],
              'Gelen sesli arama',
            ),
            incoming: true,
            video: data['video'] == true,
          ),
        ),
      );
    } finally {
      VoiceCalls.active = false;
    }
  }

  Future<void> _fromNotification(String id) async {
    if (!RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(id) || !mounted) return;
    VoiceCalls.answerRequested.value = id;
    if (VoiceCalls.active) return;
    final uid = CoupleService.uid;
    if (uid == null) return;
    final doc = await VoiceCalls.collection
        .doc(id)
        .get(const GetOptions(source: Source.server));
    if (doc.data()?['callee'] != uid) return;
    _seen.remove(id);
    await _receive(doc, uid);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _auth == null) {
      _initialize();
      return;
    }
    if (_foreground) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        VoiceCalls.collection
            .where('callee', isEqualTo: uid)
            .get()
            .then((snapshot) {
              for (final doc in snapshot.docs) {
                _receive(doc, uid).catchError((_) {});
              }
            })
            .catchError((_) {});
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.cancel();
    _incoming?.cancel();
    _native?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class VoiceCallScreen extends StatefulWidget {
  final DocumentReference<Map<String, dynamic>> reference;
  final String source, peer, name;
  final bool incoming;
  final bool video;
  const VoiceCallScreen({
    super.key,
    required this.reference,
    required this.source,
    required this.peer,
    required this.name,
    this.incoming = false,
    this.video = false,
  });
  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with WidgetsBindingObserver {
  RTCPeerConnection? _peer;
  MediaStream? _microphone;
  final _localVideo = RTCVideoRenderer();
  final _remoteVideo = RTCVideoRenderer();
  Future<void>? _videoSetup;
  bool _renderersReady = false, _videoDisposed = false, _cameraOff = false;
  bool _disposing = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _signaling;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ice;
  final _remoteCandidates = <RTCIceCandidate>[];
  final _localCandidates = <RTCIceCandidate>[];
  final _seenCandidates = <String>{};
  Timer? _ticker;
  Timer? _connectionTimeout;
  Timer? _disconnectTimeout;
  Timer? _streamRetry;
  Timer? _callInfoTimer;
  DateTime? _started;
  DateTime? _connectedAt;

  bool _speakerOn = false;
  bool _videoControlsOpen = false;
  RTCRtpSender? _videoSender;
  bool _selfLarge = false;
  bool _pipDragged = false;
  Offset? _localVideoPosition;
  bool _receiveMuted = false, _audioBusy = false, _restartedIce = false;
  List<CallAudioOutput> _audioOutputs = [];
  CallAudioOutput? _selectedAudioOutput;
  final _remoteAudioTracks = <String, MediaStreamTrack>{};
  bool _readyToSend = false,
      _remoteSet = false,
      _busy = false,
      _closing = false,
      _ended = false,
      _muted = false,
      _connected = false,
      _candidateErrorShown = false;
  static final _missedRecorded = <String>{};
  Future<void>? _remoteDescription;
  String _status = 'Aranıyor…';
  final _uid = CoupleService.uid;
  bool _backgroundStarted = false;
  bool _backgroundProtected = false;
  bool _videoSuspendedForBackground = false;
  bool _showCallInfo = false;
  String _videoBackgroundEffect = 'off';
  AppLifecycleState _appLifecycleState = AppLifecycleState.resumed;
  StreamSubscription<NativeCallEvent>? _native;
  DateTime _ringUntil = DateTime.now().add(voiceCallRingDuration);
  CollectionReference<Map<String, dynamic>> get _candidates =>
      widget.reference.collection('candidates');
  @override
  void initState() {
    super.initState();
    SecureScreen.enable();
    WidgetsBinding.instance.addObserver(this);
    if (widget.incoming) {
      _status = widget.video ? 'Gelen görüntülü arama' : 'Gelen sesli arama';
      _ringIncoming();
      unawaited(_applyCallReminder());
    } else {
      VoiceCalls.cancelOutgoingForCollision = _yieldToSimultaneousCall;
    }
    CallBackground.initialize();
    _native = CallBackground.events.stream.listen((event) {
      if (event.id == widget.reference.id &&
          ['stop', 'stopped', 'timeout', 'dropped'].contains(event.method)) {
        final reason = switch (event.method) {
          'timeout' => _started == null ? 'unanswered' : 'connection_timeout',
          'dropped' =>
            _connectedAt == null ? 'connection_failed' : 'connection_lost',
          'stopped' => 'setup_failed',
          _ => 'call_ended',
        };
        _finish(voiceCallEndMessage(reason), reason: reason);
      }
    });
    VoiceCalls.answerRequested.addListener(_answerFromNotification);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _answerFromNotification(),
    );
    if (widget.incoming) _listenSignaling();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_ended || _closing) return;
      if (FirebaseAuth.instance.currentUser?.uid != _uid) {
        _finish(
          voiceCallEndMessage('account_changed'),
          reason: 'account_changed',
        );
        return;
      }
      if (_started == null && DateTime.now().isAfter(_ringUntil)) {
        _finish(voiceCallEndMessage('unanswered'), reason: 'unanswered');
        return;
      }
      if (_connectedAt != null && mounted) setState(() {});
    });
    if (!widget.incoming) _begin();
  }

  Future<void> _yieldToSimultaneousCall() async {
    if (_closing || _ended) return;
    try {
      await widget.reference
          .update({
            'state': 'ended',
            'endReason': 'caller_cancelled',
            'endedAt': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(voiceCallFailureMessage(error, video: widget.video)),
          ),
        );
      }
      return;
    }
    await _finish('Aynı anda birbirinizi arıyorsunuz', notify: false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Aynı anda birbirinizi arıyorsunuz')),
    );
    VoiceCalls.active = false;
    Navigator.of(context).pop();
  }

  Future<void> _ringIncoming() async {
    await CallBackground.cancelIncoming(widget.reference.id);
    if (!mounted || _busy || _closing || _ended || _started != null) return;
    await CallRingtone.ring(widget.reference.id).catchError((_) {});
  }

  Future<void> _applyCallReminder() async {
    if (!await callReminderEnabled()) return;
    final text = await callReminderText();
    if (mounted &&
        widget.incoming &&
        _started == null &&
        !_closing &&
        !_ended) {
      setState(() => _status = text);
    }
  }

  void _answerFromNotification() {
    if (widget.incoming &&
        VoiceCalls.answerRequested.value == widget.reference.id &&
        !_ended &&
        !_closing) {
      VoiceCalls.answerRequested.value = null;
      _accept();
    }
  }

  void _toggleCallInfo() {
    _callInfoTimer?.cancel();
    setState(() => _showCallInfo = !_showCallInfo);
    if (_showCallInfo) {
      _callInfoTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showCallInfo = false);
      });
    }
  }

  String _callDuration() {
    final started = _connectedAt;
    if (started == null) return _status;
    final seconds = DateTime.now().difference(started).inSeconds;
    final hours = (seconds ~/ 3600).toString().padLeft(2, '0');
    final minutes = (seconds ~/ 60 % 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$remainder';
  }

  Future<void> _prepare() async {
    if (_closing || _ended) return;
    await FeatureAccess.require('calls');
    await FeatureAccess.require('microphone');
    if (_closing || _ended) return;
    var bluetoothAudioPermission = true;
    if (widget.video) {
      await FeatureAccess.require('camera');
      if (_closing || _ended) return;
      _videoSetup = () async {
        await _localVideo.initialize();
        await _remoteVideo.initialize();
      }();
      await _videoSetup;
      if (_closing || _ended) {
        await _release();
        return;
      }
      _renderersReady = true;
    }
    if (Platform.isAndroid) {
      try {
        bluetoothAudioPermission =
            await CallBackground.requestBluetoothAudioPermission();
        if (!bluetoothAudioPermission && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Bluetooth kulaklık kullanmak için Bluetooth iznini aç. Telefon ve hoparlör seçenekleri yine kullanılabilir.',
              ),
            ),
          );
        }
      } catch (error) {
        _audioError(error);
      }
      await Helper.setAndroidAudioConfiguration(
        AndroidAudioConfiguration.communication,
      );
    }
    if (_closing || _ended) return;
    _microphone = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': widget.video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
              'frameRate': {'ideal': 15, 'max': 20},
            }
          : false,
    });
    if (_closing || _ended) {
      await _release();
      return;
    }
    _backgroundStarted = await CallBackground.start(
      widget.reference.id,
      video: widget.video,
    );
    _backgroundProtected = _backgroundStarted || Platform.isIOS;
    if (_closing || _ended) {
      await _release();
      return;
    }
    final iceServers = await callIceServers();
    _peer = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    if (_closing || _ended) {
      await _release();
      return;
    }
    for (final track in _microphone!.getAudioTracks()) {
      await _peer!.addTrack(track, _microphone!);
    }
    for (final track in _microphone!.getVideoTracks()) {
      _videoSender = await _peer!.addTrack(track, _microphone!);
      await limitCallVideoSender(_videoSender!);
    }
    if (widget.video) {
      _localVideo.srcObject = _microphone;
      if (mounted) setState(() {});
    }
    if (Platform.isAndroid || Platform.isIOS) {
      await Helper.setSpeakerphoneOn(_speakerOn);
    }
    if (Platform.isAndroid && bluetoothAudioPermission) {
      await _refreshAudioOutputs(preferExternal: true);
    }
    _peer!.onTrack = (event) {
      if (_closing || _ended) return;
      if (event.track.kind == 'audio') {
        _remoteAudioTracks[event.track.id!] = event.track;
        setCallReceiveMuted([
          event.track,
        ], _receiveMuted).catchError(_audioError);
      }
      if (widget.video && event.streams.isNotEmpty) {
        _remoteVideo.srcObject = event.streams.first;
        if (mounted) setState(() {});
      }
    };
    _peer!.onIceCandidate = (candidate) {
      if (_closing || _ended || candidate.candidate == null) return;
      if (_readyToSend) {
        _sendCandidate(candidate).catchError((Object error) {
          if (_candidateErrorShown || _closing || _ended || !mounted) return;
          _candidateErrorShown = true;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                voiceCallFailureMessage(error, video: widget.video),
              ),
            ),
          );
        });
      } else {
        _localCandidates.add(candidate);
      }
    };
    _peer!.onConnectionState = (state) {
      if (_closing || _ended || !mounted) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _connectionTimeout?.cancel();
        _disconnectTimeout?.cancel();
        if (!_connected) {
          _connectedAt = DateTime.now();
          // Bazi telefonlarda sinir ancak baglantidan sonra uygulanabiliyor.
          final sender = _videoSender;
          if (sender != null) unawaited(limitCallVideoSender(sender));
          if (_backgroundStarted) {
            unawaited(CallBackground.connected(widget.reference.id));
          }
        }
        setState(() {
          // WhatsApp gibi: baglaninca karsi taraf buyuk, kendi goruntun kucuk.
          if (!_connected) _selfLarge = false;
          _connected = true;
          _status = 'Görüşme sürüyor';
        });
        if (Platform.isAndroid || Platform.isIOS) {
          unawaited(
            Helper.setSpeakerphoneOn(_speakerOn).catchError((Object error) {
              _audioError(error);
            }),
          );
        }
        for (final track in _remoteAudioTracks.values) {
          unawaited(
            setCallReceiveMuted([track], _receiveMuted).catchError(_audioError),
          );
        }
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _connectionDropped();
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        _connectionDropped();
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateConnecting) {
        _connected = false;
        if (_started != null) {
          setState(() => _status = 'Bağlantı yeniden kuruluyor…');
        }
      }
    };
    if (widget.incoming) _listenCandidates();
  }

  void _connectionDropped() {
    _connected = false;
    if (!_restartedIce && _peer != null) {
      _restartedIce = true;
      unawaited(_peer!.restartIce().catchError((_) {}));
    }
    if (_started == null) {
      setState(() => _status = 'Bağlanıyor…');
      return;
    }
    setState(() => _status = 'Bağlantı yeniden kuruluyor…');
    _disconnectTimeout ??= Timer(voiceCallDisconnectGracePeriod, () {
      if (_started == null || _connected || _closing || _ended) return;
      _finish(
        _connectedAt == null
            ? voiceCallEndMessage('connection_failed')
            : voiceCallEndMessage('connection_lost'),
        reason: _connectedAt == null ? 'connection_failed' : 'connection_lost',
      );
    });
  }

  void _audioError(Object error) {
    if (mounted && !_closing && !_ended) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(voiceCallFailureMessage(error, video: widget.video)),
        ),
      );
    }
  }

  Future<void> _toggleSpeaker() async {
    if (_audioBusy || _microphone == null || _ended || _closing) return;
    setState(() => _audioBusy = true);
    try {
      final next = !_speakerOn;
      final speaker = _audioOutputs.where((output) => output.type == 'speaker');
      if (Platform.isAndroid && speaker.isNotEmpty) {
        final output = next
            ? speaker.first
            : _audioOutputs.firstWhere(
                (device) => device.type == 'earpiece',
                orElse: () => _audioOutputs.firstWhere(
                  (device) => device.type != 'speaker',
                  orElse: () => speaker.first,
                ),
              );
        if (!await CallBackground.selectAudioOutput(output.id)) {
          throw StateError('Ses çıkışı seçilemedi.');
        }
        if (mounted && !_ended) {
          setState(() {
            _speakerOn = output.type == 'speaker';
            _selectedAudioOutput = output;
          });
        }
      } else {
        await Helper.setSpeakerphoneOn(next);
        if (mounted && !_ended) setState(() => _speakerOn = next);
      }
    } catch (error) {
      _audioError(error);
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  Future<void> _refreshAudioOutputs({bool preferExternal = false}) async {
    final outputs = await CallBackground.audioOutputs();
    if (!preferExternal) {
      final selected = outputs.where((output) => output.selected).firstOrNull;
      if (mounted) {
        setState(() {
          _audioOutputs = outputs;
          _selectedAudioOutput = selected;
        });
      }
      return;
    }
    if (mounted) setState(() => _audioOutputs = outputs);
    final preferred = outputs.where(
      (output) =>
          output.type == 'bluetooth' ||
          output.type == 'wired' ||
          output.type == 'usb',
    );
    if (preferred.isNotEmpty) {
      await _selectAudioOutput(preferred.first);
    }
  }

  Future<void> _selectAudioOutput(CallAudioOutput output) async {
    if (_audioBusy || _microphone == null || _ended || _closing) return;
    setState(() => _audioBusy = true);
    try {
      if (!await CallBackground.selectAudioOutput(output.id)) {
        throw StateError('Ses çıkışı artık kullanılamıyor.');
      }
      if (mounted && !_ended) {
        setState(() {
          _selectedAudioOutput = output;
          _speakerOn = output.type == 'speaker';
          _audioOutputs = _audioOutputs
              .map(
                (candidate) => CallAudioOutput(
                  id: candidate.id,
                  type: candidate.type,
                  label: candidate.label,
                  selected: candidate.id == output.id,
                ),
              )
              .toList();
        });
      }
    } catch (error) {
      _audioError(error);
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  Future<void> _showAudioOutputs() async {
    try {
      if (!await CallBackground.requestBluetoothAudioPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bluetooth izni verilmedi.')),
          );
        }
        return;
      }
      await _refreshAudioOutputs();
    } catch (error) {
      _audioError(error);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: _audioOutputs.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Kullanılabilir ses çıkışı bulunamadı. Kulaklığın bağlı ve Bluetooth izninin açık olduğundan emin ol.',
                  textAlign: TextAlign.center,
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final output in _audioOutputs)
                    ListTile(
                      leading: Icon(switch (output.type) {
                        'speaker' => Icons.volume_up,
                        'earpiece' => Icons.phone_in_talk,
                        'bluetooth' || 'wired' || 'usb' => Icons.headphones,
                        _ => Icons.volume_up_outlined,
                      }),
                      title: Text(output.label),
                      trailing:
                          output.selected ||
                              _selectedAudioOutput?.id == output.id
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () async {
                        Navigator.pop(context);
                        await _selectAudioOutput(output);
                      },
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _toggleReceive() async {
    if (_audioBusy || _microphone == null || _ended || _closing) return;
    final previous = _receiveMuted;
    setState(() {
      _audioBusy = true;
      _receiveMuted = !previous;
    });
    try {
      await setCallReceiveMuted(_remoteAudioTracks.values, _receiveMuted);
    } catch (error) {
      if (mounted) setState(() => _receiveMuted = previous);
      await setCallReceiveMuted(
        _remoteAudioTracks.values,
        previous,
      ).catchError((_) {});
      _audioError(error);
    } finally {
      if (mounted) setState(() => _audioBusy = false);
    }
  }

  void _toggleMicrophone() {
    if (_microphone == null || _ended || _closing) return;
    setState(() => _muted = !_muted);
    for (final track in _microphone!.getAudioTracks()) {
      track.enabled = !_muted;
    }
  }

  Future<void> _switchCamera() async {
    try {
      for (final track
          in _microphone?.getVideoTracks() ?? <MediaStreamTrack>[]) {
        await Helper.switchCamera(track);
      }
    } catch (error) {
      _audioError(error);
    }
  }

  void _listenCandidates() {
    _ice?.cancel();
    _ice = _candidates
        .where('owner', isEqualTo: widget.peer)
        .snapshots()
        .listen((snapshot) {
          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.removed ||
                !_seenCandidates.add(change.doc.id)) {
              continue;
            }
            final data = change.doc.data()!;
            final candidate = RTCIceCandidate(
              data['candidate'] as String,
              data['sdpMid'] as String?,
              data['sdpMLineIndex'] as int?,
            );
            if (_remoteSet) {
              _peer?.addCandidate(candidate).catchError(_fail);
            } else {
              _remoteCandidates.add(candidate);
            }
          }
        }, onError: _handleStreamError);
  }

  void _listenSignaling() {
    _signaling?.cancel();
    _signaling = widget.reference.snapshots().listen((doc) {
      _changed(doc).catchError(_fail);
    }, onError: _handleStreamError);
  }

  void _handleStreamError(Object error) {
    if (error is FirebaseException &&
        const {'unavailable', 'deadline-exceeded'}.contains(error.code)) {
      if (mounted && !_closing && !_ended) {
        setState(
          () => _status = 'Bağlantı kesildi; görüşme yeniden bağlanıyor…',
        );
      }
      _streamRetry ??= Timer(const Duration(seconds: 3), () {
        _streamRetry = null;
        if (_closing || _ended) return;
        _listenSignaling();
        if (_ice != null) _listenCandidates();
      });
      return;
    }
    _fail(error);
  }

  Future<void> _sendCandidate(RTCIceCandidate candidate) => _candidates
      .add({
        'owner': _uid,
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      })
      .then((_) {});
  Future<void> _flush() async {
    _readyToSend = true;
    for (final candidate in _localCandidates) {
      await _sendCandidate(candidate);
    }
    _localCandidates.clear();
  }

  Future<void> _begin() async {
    setState(() => _busy = true);
    try {
      await _prepare();
      if (_closing || _ended) return;
      final offer = await _peer!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': widget.video,
      });
      await _peer!.setLocalDescription(offer);
      unawaited(CallRingtone.ringback(widget.reference.id).catchError((_) {}));
      await widget.reference.set({
        'sourceKey': widget.source,
        'sourceType': widget.source.split('/')[0],
        'sourceId': widget.source.split('/')[1],
        'caller': _uid,
        'callee': widget.peer,
        'state': 'ringing',
        'offer': {'type': offer.type, 'sdp': offer.sdp},
        'createdAt': FieldValue.serverTimestamp(),
        if (widget.video) 'video': true,
      });
      _listenSignaling();
      if (_closing || _ended) {
        await widget.reference
            .update({
              'state': 'ended',
              'endReason': 'caller_cancelled',
              'endedAt': FieldValue.serverTimestamp(),
            })
            .catchError((_) {});
        _cleanup().catchError((_) {});
        return;
      }
      _listenCandidates();
      await _flush();
      CallBackground.notify(widget.reference.id, 'ring').catchError((error) {
        if (mounted && !_ended) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                voiceCallFailureMessage(error, video: widget.video),
              ),
            ),
          );
        }
      });
    } catch (error) {
      _fail(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept() async {
    if (_busy || _closing || _ended) return;
    unawaited(CallRingtone.stop(widget.reference.id).catchError((_) {}));
    unawaited(CallBackground.cancelIncoming(widget.reference.id));
    setState(() => _busy = true);
    try {
      final doc = await widget.reference.get(
        const GetOptions(source: Source.server),
      );
      final data = doc.data();
      if (data == null || data['state'] != 'ringing') {
        throw Exception('Arama sona ermiş.');
      }
      await _prepare();
      if (_closing || _ended) return;
      final offer = data['offer'] as Map;
      await _setRemote(offer);
      final answer = await _peer!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': widget.video,
      });
      await _peer!.setLocalDescription(answer);
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final current = (await transaction.get(widget.reference)).data();
        if (current?['state'] != 'ringing') {
          throw Exception('Arama sona ermiş.');
        }
        transaction.update(widget.reference, {
          'state': 'accepted',
          'answer': {'type': answer.type, 'sdp': answer.sdp},
          'startedAt': FieldValue.serverTimestamp(),
        });
      });
      if (_closing || _ended) return;
      await _flush();
      if (mounted) setState(() => _status = 'Bağlanıyor…');
    } catch (error) {
      _fail(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setRemote(Map data) =>
      _remoteDescription ??= _applyRemote(data);
  Future<void> _applyRemote(Map data) async {
    if (_remoteSet) return;
    await _peer!.setRemoteDescription(
      RTCSessionDescription(data['sdp'] as String, data['type'] as String),
    );
    _remoteSet = true;
    for (final candidate in _remoteCandidates) {
      await _peer!.addCandidate(candidate);
    }
    _remoteCandidates.clear();
  }

  Future<void> _changed(DocumentSnapshot<Map<String, dynamic>> doc) async {
    if (_closing || _ended) return;
    if (!doc.exists) return;
    final data = doc.data();
    if (data == null || data.isEmpty || data['state'] == null) return;
    if (doc.metadata.isFromCache && data['state'] != 'accepted') return;
    final reason = data['endReason'];
    final endedAt = data['endedAt'];
    final explicitEnd =
        data['state'] == 'ended' ||
        data['state'] == 'rejected' ||
        reason == 'rejected';
    if (explicitEnd) {
      if (endedAt is! Timestamp ||
          reason is! String ||
          !voiceCallTerminalReasons.contains(reason)) {
        return;
      }
      await _finish(voiceCallEndMessage(reason), notify: false);
      return;
    }
    final created = data['createdAt'];
    if (created is Timestamp) {
      _ringUntil = created.toDate().add(voiceCallRingDuration);
    }
    if (data['state'] == 'accepted') {
      final started = data['startedAt'];
      _started = started is Timestamp
          ? started.toDate()
          : (_started ?? DateTime.now());
      if (_connectionTimeout == null && !_connected) {
        if (_backgroundStarted) {
          unawaited(CallBackground.connecting(widget.reference.id));
        }
        _connectionTimeout = Timer(voiceCallConnectionTimeout, () {
          if (!_connected && !_closing && !_ended) {
            _finish(
              voiceCallEndMessage('connection_timeout'),
              reason: 'connection_timeout',
            );
          }
        });
      }
      if (!_connected) {
        unawaited(CallBackground.cancelIncoming(widget.reference.id));
        unawaited(CallRingtone.stop(widget.reference.id).catchError((_) {}));
      }
      if (!widget.incoming && _peer != null && !_remoteSet) {
        final answer = data['answer'];
        if (answer is! Map) return;
        await _setRemote(answer);
      }
      if (mounted) {
        setState(
          () => _status = _connected ? 'Görüşme sürüyor' : 'Bağlanıyor…',
        );
      }
    }
  }

  void _fail(Object error) {
    _finish(
      voiceCallFailureMessage(error, video: widget.video),
      reason: 'setup_failed',
    );
  }

  Future<void> _release() async {
    _remoteAudioTracks.clear();
    final localVideoTrack = _microphone?.getVideoTracks().firstOrNull;
    if (Platform.isAndroid && localVideoTrack != null) {
      try {
        await const MethodChannel(
          'app/call_video_background',
        ).invokeMethod<void>('setEffect', {
          'trackId': localVideoTrack.id,
          'effect': 'off',
        });
      } catch (_) {}
    }
    if (widget.video && !_videoDisposed) {
      _videoDisposed = true;
      await _videoSetup?.catchError((_) {});
      _renderersReady = false;
      _localVideo.srcObject = null;
      _remoteVideo.srcObject = null;
      await _localVideo.dispose().catchError((_) {});
      await _remoteVideo.dispose().catchError((_) {});
    }
    final mic = _microphone;
    _microphone = null;
    for (final track in mic?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop().catchError((_) {});
    }
    await mic?.dispose().catchError((_) {});
    final peer = _peer;
    _peer = null;
    await peer?.close().catchError((_) {});
    await peer?.dispose().catchError((_) {});
    await CallBackground.stop(widget.reference.id);
  }

  Future<void> _recordCallEvent(String? reason, {bool answered = false}) async {
    final text = voiceCallEventText(
      video: widget.video,
      reason: reason,
      answered: answered,
    );
    final parts = widget.source.split('/');
    try {
      if (parts.length != 2) {
        throw StateError('Arama sohbeti tanınamadı.');
      }
      if (parts.first == 'chat') {
        await ChatService.recordCallEvent(parts[1], widget.reference.id, text);
      } else if (parts.first == 'couple') {
        await CoupleService.recordCallEvent(
          parts[1],
          widget.reference.id,
          text,
        );
      } else {
        throw StateError('Arama sohbeti tanınamadı.');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Arama sonucu sohbete gönderilemedi: ${voiceCallFailureMessage(error, video: widget.video)}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _finish(
    String status, {
    bool notify = true,
    String reason = 'call_ended',
  }) async {
    if (_closing || _ended) return;
    _closing = true;
    if (_started != null || _connectedAt != null) {
      unawaited(CallRingtone.endTone(widget.reference.id).catchError((_) {}));
    }
    unawaited(CallRingtone.stop(widget.reference.id).catchError((_) {}));
    if (mounted && !_disposing) setState(() {});
    _ticker?.cancel();
    _callInfoTimer?.cancel();
    _connectionTimeout?.cancel();
    _disconnectTimeout?.cancel();
    _streamRetry?.cancel();
    try {
      await _release();
      await _ice?.cancel();
      if (notify) {
        var endedStateSaved = false;
        try {
          await widget.reference
              .update({
                'state': 'ended',
                'endReason': reason,
                'endedAt': FieldValue.serverTimestamp(),
              })
              .timeout(const Duration(seconds: 5));
          endedStateSaved = true;
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Arama durumu kaydedilemedi: ${voiceCallFailureMessage(error, video: widget.video)}',
                ),
              ),
            );
          }
        }
        // Cevapsiz arama (sure doldu veya arayan acilmadan kapatti) kisi
        // ayrintilarindaki ayar aciksa sohbete yazilir. Eskiden yalnizca
        // sure dolunca yaziliyordu; cogu arama acilmadan kapatildigi icin
        // sohbete hic dusmuyordu.
        final missed =
            endedStateSaved &&
            isMissedCall(
              incoming: widget.incoming,
              answered: _started != null,
              reason: reason,
            );
        if (missed &&
            await missedCallLogEnabled(widget.source) &&
            _missedRecorded.add(widget.reference.id)) {
          await _recordCallEvent('missed');
        }
        if (missed && reason == 'unanswered') {
          await CallBackground.notify(
            widget.reference.id,
            'missed',
          ).catchError((_) {});
        } else {
          await CallBackground.notify(
            widget.reference.id,
            'end',
          ).catchError((_) {});
        }
      }
    } finally {
      _ended = true;
      _closing = false;
      if (mounted) setState(() => _status = status);
      _cleanup().catchError((_) {});
    }
  }

  Future<void> _cleanup() async {
    // Only the caller removes transient signaling, after the peer sees the end.
    if (widget.incoming) return;
    await Future<void>.delayed(const Duration(seconds: 3));
    final data = (await widget.reference.get()).data();
    if (data == null || data['state'] != 'ended') return;
    final docs = await _candidates.limit(200).get();
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in docs.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(widget.reference);
    await batch.commit();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appLifecycleState = state;
    if (widget.video && Platform.isIOS) {
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        _videoSuspendedForBackground = true;
        for (final track
            in _microphone?.getVideoTracks() ?? <MediaStreamTrack>[]) {
          track.enabled = false;
        }
      } else if (state == AppLifecycleState.resumed &&
          _videoSuspendedForBackground) {
        _videoSuspendedForBackground = false;
        for (final track
            in _microphone?.getVideoTracks() ?? <MediaStreamTrack>[]) {
          track.enabled = !_cameraOff;
        }
      }
    }
  }

  @override
  void dispose() {
    _disposing = true;
    if (!widget.incoming) VoiceCalls.cancelOutgoingForCollision = null;
    unawaited(CallRingtone.stop(widget.reference.id).catchError((_) {}));
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _callInfoTimer?.cancel();
    _signaling?.cancel();
    _ice?.cancel();
    _native?.cancel();
    VoiceCalls.answerRequested.removeListener(_answerFromNotification);
    _connectionTimeout?.cancel();
    _disconnectTimeout?.cancel();
    _streamRetry?.cancel();
    if (!_ended &&
        !_closing &&
        !(_backgroundProtected &&
            _appLifecycleState != AppLifecycleState.resumed)) {
      final reason = widget.incoming && _started == null
          ? 'rejected'
          : (!widget.incoming && _started == null
                ? 'caller_cancelled'
                : 'call_ended');
      _finish(voiceCallEndMessage(reason), reason: reason);
    }
    super.dispose();
  }

  Widget _callControls() => CallControls(
    muted: _muted,
    speakerOn: _speakerOn,
    receiveMuted: _receiveMuted,
    video: widget.video,
    cameraOff: _cameraOff,
    audioBusy: _audioBusy,
    enabled: !_closing,
    audioRouteLabel: _selectedAudioOutput?.label ?? 'Ses çıkışı',
    onAudioRoute: Platform.isAndroid ? _showAudioOutputs : null,
    onMicrophone: _toggleMicrophone,
    onSpeaker: _toggleSpeaker,
    onReceive: _toggleReceive,
    onCamera: () {
      setState(() => _cameraOff = !_cameraOff);
      for (final track in _microphone!.getVideoTracks()) {
        track.enabled = !_cameraOff;
      }
    },
    onSwitchCamera: _switchCamera,
    backgroundBlur: _videoBackgroundEffect == 'blur',
    onBlur: widget.video ? _toggleBlur : null,
    onBackgroundOptions: widget.video ? _showVideoBackgroundOptions : null,
  );

  /// Yildiza dokununca: bulanik arka plan acilir/kapanir.
  Future<void> _toggleBlur() =>
      _setVideoBackground(_videoBackgroundEffect == 'blur' ? 'off' : 'blur');

  Future<void> _showVideoBackgroundOptions() async {
    final effect = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Görüntülü arama arka planı')),
            _backgroundOption(context, 'off', 'Kapalı', Icons.close),
            _backgroundOption(context, 'blur', 'Bulanıklaştır', Icons.blur_on),
            _backgroundOption(context, 'white', 'Düz beyaz', Icons.crop_square),
            _backgroundOption(
              context,
              'image',
              'Görsel seç',
              Icons.image_outlined,
            ),
          ],
        ),
      ),
    );
    if (effect == null || !mounted) return;
    Uint8List? imageBytes;
    if (effect == 'image') {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (image == null || !mounted) return;
      imageBytes = await image.readAsBytes();
      if (!mounted) return;
      if (imageBytes.length > 5 * 1024 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Görsel 5 MB’tan küçük olmalı.')),
        );
        return;
      }
    }
    await _setVideoBackground(effect, imageBytes: imageBytes);
  }

  Future<void> _setVideoBackground(
    String effect, {
    Uint8List? imageBytes,
  }) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Arka plan efekti şu anda Android’de kullanılabilir.'),
        ),
      );
      return;
    }
    final track = _microphone?.getVideoTracks().firstOrNull;
    final trackId = track?.id;
    if (trackId == null || trackId.isEmpty) return;
    try {
      final arguments = <String, Object>{'trackId': trackId, 'effect': effect};
      if (imageBytes != null) arguments['imageBytes'] = imageBytes;
      await const MethodChannel(
        'app/call_video_background',
      ).invokeMethod<bool>('setEffect', arguments);
      if (mounted) setState(() => _videoBackgroundEffect = effect);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Arka plan değiştirilemedi: $error')),
        );
      }
    }
  }

  Widget _backgroundOption(
    BuildContext context,
    String value,
    String label,
    IconData icon,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    trailing: _videoBackgroundEffect == value ? const Icon(Icons.check) : null,
    onTap: () => Navigator.pop(context, value),
  );

  Future<void> _hangUp(BuildContext context) async {
    await _finish(
      widget.incoming && _started == null
          ? 'Arama reddedildi.'
          : 'Arama sona erdi.',
      reason: widget.incoming && _started == null
          ? 'rejected'
          : (!widget.incoming && _started == null
                ? 'caller_cancelled'
                : 'call_ended'),
    );
    if (context.mounted) Navigator.pop(context);
  }

  /// Baglanti sonrasi alt panel: kapaliyken yalnizca ince bir tutamak
  /// (ekrani daraltmaz), dokununca veya yukari kaydirinca acilir.
  Widget _videoPanel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void setOpen(bool open) {
      if (_videoControlsOpen != open) {
        setState(() => _videoControlsOpen = open);
      }
    }

    final handle = GestureDetector(
      key: const Key('call-controls-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setOpen(!_videoControlsOpen),
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity < -50) setOpen(true);
        if (velocity > 50) setOpen(false);
      },
      child: Semantics(
        button: true,
        label: _videoControlsOpen ? 'Kontrolleri gizle' : 'Kontrolleri aç',
        child: SizedBox(
          height: 22,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: _videoControlsOpen
                    ? scheme.onSurfaceVariant
                    : Colors.white.withValues(alpha: .85),
                borderRadius: BorderRadius.circular(3),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: _videoControlsOpen
            ? scheme.surface.withValues(alpha: .94)
            : Colors.transparent,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          handle,
          ClipRect(
            child: AnimatedAlign(
              alignment: Alignment.topCenter,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              heightFactor: _videoControlsOpen ? 1 : 0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _callControls(),
                    if (_receiveMuted)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'Karşı tarafın sesi bu telefonda kapalı.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffbf2c35),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 30,
                          vertical: 16,
                        ),
                      ),
                      icon: const Icon(Icons.call_end),
                      onPressed: () => _hangUp(context),
                      label: const Text('Aramayı bitir'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showVideo = widget.video && _renderersReady && !_closing && !_ended;
    // Baglanti kurulunca WhatsApp duzeni: ust cubuk yok, goruntu tam ekran,
    // kontroller altta ince tutamakla acilan panelde. Baglanti oncesi ekran ayni.
    final connectedVideo = showVideo && _connectedAt != null;
    Widget identity({bool overlay = false}) => Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: overlay
                ? const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  )
                : Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            _status,
            textAlign: TextAlign.center,
            style: overlay ? const TextStyle(color: Colors.white) : null,
          ),
        ],
      ),
    );
    return PopScope(
      canPop: _ended,
      onPopInvokedWithResult: (popped, _) async {
        if (!popped) await _hangUp(context);
      },
      child: Scaffold(
        appBar: connectedVideo
            ? null
            : AppBar(
                title: Text(widget.video ? 'Görüntülü arama' : 'Sesli arama'),
              ),
        body: SafeArea(
          top: connectedVideo,
          child: Column(
            children: [
              Expanded(
                child: showVideo
                    ? LayoutBuilder(
                        builder: (context, constraints) => ClipRect(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: RTCVideoView(
                                  _selfLarge ? _localVideo : _remoteVideo,
                                  mirror: _selfLarge,
                                  objectFit: RTCVideoViewObjectFit
                                      .RTCVideoViewObjectFitCover,
                                ),
                              ),
                              Positioned(
                                top: 12,
                                right: 12,
                                // Yildiz: dokun = bulanik arka plan ac/kapat,
                                // basili tut = diger arka plan secenekleri.
                                child: GestureDetector(
                                  onLongPress: _showVideoBackgroundOptions,
                                  child: Material(
                                    color: Colors.black.withValues(alpha: 0.5),
                                    shape: const CircleBorder(),
                                    child: IconButton(
                                      key: const Key('call-blur-star'),
                                      tooltip: _videoBackgroundEffect == 'blur'
                                          ? 'Bulanıklığı kapat'
                                          : 'Arka planı bulanıklaştır',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _toggleBlur,
                                      color: _videoBackgroundEffect == 'blur'
                                          ? Colors.amber
                                          : Colors.white,
                                      icon: const Icon(
                                        Icons.auto_awesome,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _toggleCallInfo,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 220),
                                    opacity: _showCallInfo ? 1 : 0,
                                    child: Container(
                                      margin: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.55,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          identity(overlay: true),
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            child: Text(
                                              _callDuration(),
                                              style: const TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Builder(
                                builder: (context) {
                                  final previewHeight =
                                      (constraints.maxHeight * 0.35)
                                          .clamp(0, connectedVideo ? 150 : 112)
                                          .toDouble();
                                  final previewWidth = connectedVideo
                                      ? 112.0
                                      : 82.0;
                                  final maxLeft =
                                      (constraints.maxWidth - previewWidth)
                                          .clamp(0, double.infinity)
                                          .toDouble();
                                  final maxTop =
                                      (constraints.maxHeight - previewHeight)
                                          .clamp(0, double.infinity)
                                          .toDouble();
                                  return Positioned(
                                    left: _localVideoPosition?.dx,
                                    top: _localVideoPosition?.dy,
                                    right: _localVideoPosition == null
                                        ? 12
                                        : null,
                                    bottom: _localVideoPosition == null
                                        ? 12
                                        : null,
                                    width: previewWidth,
                                    height: previewHeight,
                                    child: GestureDetector(
                                      onPanStart: (_) => _pipDragged = false,
                                      onPanUpdate: (details) {
                                        if (details.delta.distance > 2) {
                                          _pipDragged = true;
                                        }
                                        final previous =
                                            _localVideoPosition ??
                                            Offset(maxLeft - 12, maxTop - 12);
                                        setState(() {
                                          _localVideoPosition = Offset(
                                            (previous.dx + details.delta.dx)
                                                .clamp(0, maxLeft)
                                                .toDouble(),
                                            (previous.dy + details.delta.dy)
                                                .clamp(0, maxTop)
                                                .toDouble(),
                                          );
                                        });
                                      },
                                      onTap: () {
                                        if (_pipDragged) return;
                                        setState(
                                          () => _selfLarge = !_selfLarge,
                                        );
                                      },
                                      child: Tooltip(
                                        message: _selfLarge
                                            ? 'Karşı tarafı büyüt'
                                            : 'Kendi görüntünü büyüt',
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          child: RTCVideoView(
                                            _selfLarge
                                                ? _remoteVideo
                                                : _localVideo,
                                            mirror: !_selfLarge,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                              if (connectedVideo)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: _videoPanel(context),
                                ),
                            ],
                          ),
                        ),
                      )
                    : Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 44,
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.primaryContainer,
                                child: Icon(
                                  widget.video ? Icons.videocam : Icons.person,
                                  size: 44,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer,
                                ),
                              ),
                              identity(),
                            ],
                          ),
                        ),
                      ),
              ),
              if (!connectedVideo) ...[
                if (widget.incoming && !_ended && _started == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff247344),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _busy ? null : _accept,
                      icon: const Icon(Icons.call),
                      label: const Text('Aramayı kabul et'),
                    ),
                  ),
                if (!_ended && _microphone != null)
                  widget.video
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipRect(
                              child: AnimatedAlign(
                                alignment: Alignment.bottomCenter,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                heightFactor: _videoControlsOpen ? 1 : 0,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    0,
                                  ),
                                  child: _callControls(),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _videoControlsOpen
                                  ? 'Kontrolleri gizle'
                                  : 'Kontrolleri aç',
                              onPressed: () => setState(
                                () => _videoControlsOpen = !_videoControlsOpen,
                              ),
                              icon: Icon(
                                _videoControlsOpen
                                    ? Icons.expand_more
                                    : Icons.expand_less,
                              ),
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          child: _callControls(),
                        ),
                if (_receiveMuted && !_ended)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(
                      'Karşı tarafın sesi bu telefonda kapalı.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _ended ? null : const Color(0xffbf2c35),
                      foregroundColor: _ended ? null : Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 30,
                        vertical: 18,
                      ),
                    ),
                    icon: Icon(_ended ? Icons.close : Icons.call_end),
                    onPressed: () => _hangUp(context),
                    label: Text(
                      _ended
                          ? 'Kapat'
                          : widget.incoming && _started == null
                          ? 'Reddet'
                          : 'Aramayı bitir',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Goruntulu aramada giden video icin ust sinir: 640x480 / 15 karede bu hiz
/// net goruntu verir; sinirsiz birakildiginda WebRTC 1.5-2.5 Mbit'e cikabiliyor.
/// Ag zayiflarsa WebRTC hizi kendisi daha da dusurur.
const kCallVideoMaxBitrate = 600000;
const kCallVideoMaxFramerate = 15;

RTCRtpParameters limitCallVideoParameters(RTCRtpParameters parameters) {
  for (final encoding in parameters.encodings ?? const <RTCRtpEncoding>[]) {
    encoding.maxBitrate = kCallVideoMaxBitrate;
    encoding.maxFramerate = kCallVideoMaxFramerate;
  }
  parameters.degradationPreference = RTCDegradationPreference.BALANCED;
  return parameters;
}

Future<void> limitCallVideoSender(RTCRtpSender sender) async {
  try {
    final parameters = sender.parameters;
    if (parameters.encodings?.isEmpty ?? true) return;
    await sender.setParameters(limitCallVideoParameters(parameters));
  } catch (_) {
    // Sinir uygulanamazsa arama yine calisir; yalnizca veri tasarrufu olmaz.
  }
}
