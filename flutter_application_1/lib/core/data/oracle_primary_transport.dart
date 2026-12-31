// Birincil modun ag tasimasini yapar.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'oracle_client.dart';

/// HTTPS transport for the primary store. No token is persisted or put in URLs.
class OraclePrimaryTransport with WidgetsBindingObserver {
  final OracleDataClient identity;
  final http.Client _http;
  final http.Client Function() _streamClient;
  final Set<void Function()> _onPauseCallbacks = {};
  final Set<void Function()> _onResumeCallbacks = {};
  bool _isBackground = false;
  bool _observerAttached = false;
  bool get isForeground => !_isBackground;
  void addResumeListener(void Function() callback) =>
      _onResumeCallbacks.add(callback);
  void removeResumeListener(void Function() callback) =>
      _onResumeCallbacks.remove(callback);

  OraclePrimaryTransport(
    this.identity, {
    http.Client? client,
    http.Client Function()? streamClient,
  }) : _http = client ?? http.Client(),
       _streamClient = streamClient ?? http.Client.new {
    _attachObserver();
  }

  void _attachObserver() {
    try {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      _observerAttached = true;
      final state = binding.lifecycleState;
      _isBackground =
          state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.detached;
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (background && !_isBackground) {
      _isBackground = true;
      for (final cb in _onPauseCallbacks.toList()) {
        cb();
      }
    } else if (state == AppLifecycleState.resumed && _isBackground) {
      _isBackground = false;
      for (final cb in _onResumeCallbacks.toList()) {
        cb();
      }
    }
  }

  Future<Map<String, String>> _headers() async {
    final token = await identity.token();
    if (token == null) {
      throw OracleApiException(401, 'unauthenticated');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  OracleApiException _error(int status, dynamic body) {
    final error = body is Map ? body['error'] : null;
    return OracleApiException(
      status,
      error is Map ? error['code'] as String? ?? 'unavailable' : 'unavailable',
      error is Map ? error['message'] as String? : null,
    );
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 30),
    String? encodedBody,
  }) async {
    return (() async {
      final response = await _http.post(
        identity.base.resolve(path),
        headers: await _headers(),
        body: encodedBody ?? jsonEncode(body),
      );
      final value = await decodeOracleResponseAsync(response.bodyBytes);
      if (response.statusCode != 200) {
        throw _error(response.statusCode, value);
      }
      return Map<String, dynamic>.from(value);
    })().timeout(timeout);
  }

  Stream<Map<String, dynamic>> watch(Map<String, dynamic> body) {
    late final StreamController<Map<String, dynamic>> controller;
    http.Client? client;
    StreamSubscription<String>? lines;
    var cancelled = false;
    var stopped = false;

    Future<void> release() async {
      final current = client;
      final subscription = lines;
      client = null;
      lines = null;
      current?.close();
      await subscription?.cancel();
    }

    Future<void> connect() async {
      if (cancelled || stopped || _isBackground) {
        return;
      }
      try {
        client = _streamClient();
        final headers = await _headers().timeout(const Duration(seconds: 20));
        if (cancelled || _isBackground) {
          await release();
          return;
        }
        final request = http.Request('POST', identity.base.resolve('/v1/watch'))
          ..headers.addAll(headers)
          ..body = jsonEncode(body);
        final response = await client!
            .send(request)
            .timeout(const Duration(seconds: 20));
        if (cancelled || _isBackground) {
          await release();
          return;
        }
        if (response.statusCode != 200) {
          Object? decoded;
          try {
            decoded = jsonDecode(await response.stream.bytesToString());
          } catch (_) {}
          throw _error(response.statusCode, decoded);
        }
        var event = '';
        final data = <String>[];
        lines = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(seconds: 45))
            .listen(
              (line) {
                if (cancelled || _isBackground) {
                  return;
                }
                try {
                  if (line.isEmpty) {
                    if (data.isNotEmpty) {
                      final value = jsonDecode(data.join('\n'));
                      if (event == 'failure') {
                        throw _error(503, value);
                      }
                      if (value is! Map) {
                        throw const FormatException('Sunucu akisi okunamadi.');
                      }
                      controller.add(Map<String, dynamic>.from(value));
                    }
                    event = '';
                    data.clear();
                  } else if (line.startsWith('data:')) {
                    data.add(line.substring(5).trimLeft());
                  } else if (line.startsWith('event:')) {
                    event = line.substring(6).trim();
                  }
                } catch (error, stack) {
                  if (!cancelled && !stopped && !controller.isClosed) {
                    stopped = true;
                    cancelled = true;
                    final denied =
                        error is OracleApiException &&
                        (error.status == 401 || error.status == 403);
                    if (denied) {
                      controller.addError(error, stack);
                    }
                    unawaited(
                      release().then((_) {
                        if (!controller.isClosed) {
                          controller.close();
                        }
                      }),
                    );
                  }
                }
              },
              onError: (Object error, StackTrace stack) {
                if (stopped || _isBackground) {
                  return;
                }
                stopped = true;
                cancelled = true;
                final denied =
                    error is OracleApiException &&
                    (error.status == 401 || error.status == 403);
                if (denied && !controller.isClosed) {
                  controller.addError(error, stack);
                }
                unawaited(
                  release().then((_) {
                    if (!controller.isClosed) {
                      controller.close();
                    }
                  }),
                );
              },
              onDone: () {
                if (stopped || _isBackground) {
                  return;
                }
                stopped = true;
                cancelled = true;
                unawaited(
                  release().then((_) {
                    if (!controller.isClosed) {
                      controller.close();
                    }
                  }),
                );
              },
            );
        if (cancelled || _isBackground) {
          await release();
        }
      } catch (error, stack) {
        if (stopped || _isBackground) {
          return;
        }
        stopped = true;
        cancelled = true;
        final denied =
            error is OracleApiException &&
            (error.status == 401 || error.status == 403);
        if (denied && !controller.isClosed) {
          controller.addError(error, stack);
        }
        unawaited(
          release().then((_) {
            if (!controller.isClosed) {
              controller.close();
            }
          }),
        );
      }
    }

    void handlePause() {
      if (!cancelled && !stopped) {
        unawaited(release());
      }
    }

    void handleResume() {
      if (!cancelled && !stopped && client == null && lines == null) {
        unawaited(connect());
      }
    }

    Future<void> cancel() async {
      if (stopped) {
        return;
      }
      stopped = true;
      cancelled = true;
      _onPauseCallbacks.remove(handlePause);
      _onResumeCallbacks.remove(handleResume);
      await release();
    }

    controller = StreamController<Map<String, dynamic>>(
      onListen: () {
        _onPauseCallbacks.add(handlePause);
        _onResumeCallbacks.add(handleResume);
        if (!_isBackground) {
          unawaited(connect());
        }
      },
      onCancel: cancel,
    );
    return controller.stream;
  }

  /// [abort] tamamlanirsa istek ve gelen yanit yarida kesilir.
  Future<Uint8List> mediaBytes(
    List<String> paths, {
    Future<void>? abort,
  }) async {
    final request =
        http.AbortableRequest(
            'POST',
            identity.base.resolve('/v1/media/chunks'),
            abortTrigger: abort,
          )
          ..headers.addAll(await _headers())
          ..body = jsonEncode({'paths': paths});
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      dynamic error;
      try {
        error = jsonDecode(response.body);
      } catch (_) {}
      throw _error(response.statusCode, error);
    }
    if (response.bodyBytes.length > 16 * 460850 + 6) {
      throw const FormatException('Medya yaniti cok buyuk.');
    }
    return response.bodyBytes;
  }

  void close() {
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAttached = false;
    }
    _onPauseCallbacks.clear();
    _onResumeCallbacks.clear();
    _http.close();
  }
}
