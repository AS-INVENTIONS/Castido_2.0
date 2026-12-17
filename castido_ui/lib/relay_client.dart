import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'castido_logger.dart';
import 'guest_manager.dart';

class CastidoRelayClient {
  final CastidoGuestManager guestManager;
  final int localPort;
  final ValueNotifier<String> status = ValueNotifier<String>('off'); // off | connecting | connected | error

  WebSocket? _ws;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  final HttpClient _http = HttpClient();

  CastidoRelayClient({
    required this.guestManager,
    this.localPort = 2026,
  });

  bool get isConnected => status.value == 'connected';

  void sync() {
    if (_disposed) return;
    final cfg = guestManager.config;
    if (!cfg.enabled || !cfg.relayEnabled || cfg.relayUrl.trim().isEmpty) {
      disconnect();
      return;
    }
    if (_ws != null && (status.value == 'connected' || status.value == 'connecting')) {
      return;
    }
    _connect();
  }

  Future<void> reconnect() async {
    disconnect();
    await Future.delayed(const Duration(milliseconds: 200));
    sync();
  }

  void disconnect() {
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
    if (status.value != 'off') status.value = 'off';
  }

  Future<void> _connect() async {
    if (_disposed) return;
    final cfg = guestManager.config;
    final base = cfg.relayUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return;

    final wsBase = base.startsWith('https://')
        ? base.replaceFirst('https://', 'wss://')
        : (base.startsWith('http://') ? base.replaceFirst('http://', 'ws://') : 'wss://$base');
    final wsUrl = '$wsBase/ws?room=${Uri.encodeComponent(cfg.relayRoomId)}&secret=${Uri.encodeComponent(cfg.relaySecret)}';

    status.value = 'connecting';
    try {
      _ws = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 8));
      status.value = 'connected';
      CastidoLogger.success('4G/5G Relay Connected: $base');

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _ws?.add(jsonEncode({'type': 'ping'}));
        } catch (_) {}
      });

      _ws!.listen(
        (data) => _handleMessage(data),
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );
    } catch (e) {
      CastidoLogger.warn('Relay connect failed: $e');
      status.value = 'error';
      _scheduleRetry();
    }
  }

  void _onDisconnected() {
    _pingTimer?.cancel();
    _ws = null;
    final cfg = guestManager.config;
    if (!_disposed && cfg.enabled && cfg.relayEnabled && cfg.relayUrl.isNotEmpty) {
      status.value = 'error';
      _scheduleRetry();
    } else {
      status.value = 'off';
    }
  }

  void _scheduleRetry() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      sync();
    });
  }

  Future<void> _handleMessage(dynamic raw) async {
    try {
      final msg = jsonDecode(raw.toString());
      if (msg is! Map || msg['type'] != 'http_req') return;

      final String reqId = (msg['id'] ?? '').toString();
      final String method = (msg['method'] ?? 'GET').toString().toUpperCase();
      final String path = (msg['path'] ?? '/').toString();
      final String guestToken = (msg['guestToken'] ?? '').toString();
      final String body = (msg['body'] ?? '').toString();

      // Strict Guest-only path guard inside TV too
      final purePath = Uri.parse('http://127.0.0.1$path').path;
      final allowed = purePath == '/guest' ||
          purePath == '/guest_sdk.js' ||
          purePath.startsWith('/guest_assets/') ||
          purePath.startsWith('/api/guest/');
      if (!allowed) {
        _sendWsResponse(reqId, 403, 'application/json', utf8.encode('{"ok":false,"error":"Forbidden"}'), null);
        return;
      }

      final uri = Uri.parse('http://127.0.0.1:$localPort$path');
      final req = await _http.openUrl(method, uri);
      if (guestToken.isNotEmpty) req.headers.set('x-castido-guest-token', guestToken);
      if (method == 'POST') {
        req.headers.contentType = ContentType.json;
        req.write(body);
      }
      final res = await req.close();
      final bytes = await res.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
      final ct = res.headers.contentType?.toString() ?? 'text/plain; charset=utf-8';
      final csp = res.headers.value('content-security-policy');
      _sendWsResponse(reqId, res.statusCode, ct, bytes, csp);
    } catch (e) {
      CastidoLogger.warn('Relay forward error: $e');
    }
  }

  void _sendWsResponse(String id, int statusCode, String contentType, List<int> bytes, String? csp) {
    try {
      _ws?.add(jsonEncode({
        'id': id,
        'status': statusCode,
        'contentType': contentType,
        if (csp != null) 'csp': csp,
        'bodyBase64': base64Encode(bytes),
      }));
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    disconnect();
    _http.close(force: true);
  }
}
