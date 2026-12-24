import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'guest_manager.dart';
import 'profile_manager.dart';
import 'security_guard.dart';
import 'theme_installer.dart';
import 'theme_vault.dart';


class _CastidoRateLimiter {
  final Map<String, List<int>> _requestTimestamps = {};
  final Map<String, List<int>> _failedAuthTimestamps = {};
  final Map<String, int> _lockoutUntil = {};

  bool isIpAllowed(String ip) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final lockedUntil = _lockoutUntil[ip] ?? 0;
    if (now < lockedUntil) return false;

    final reqs = _requestTimestamps.putIfAbsent(ip, () => []);
    reqs.removeWhere((t) => now - t > 1000);
    if (reqs.length >= 45) {
      CastidoLogger.warn('Rate limit exceeded: IP $ip flooded >45 req/sec');
      return false;
    }
    reqs.add(now);
    return true;
  }

  void recordFailedAuth(String ip) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final fails = _failedAuthTimestamps.putIfAbsent(ip, () => []);
    fails.removeWhere((t) => now - t > 120000); // 2 minutes window
    fails.add(now);
    if (fails.length >= 5) {
      _lockoutUntil[ip] = now + 300000; // 5 minutes lockout
      CastidoLogger.error('SECURITY LOCKOUT: IP $ip blocked for 5 minutes after 5 failed auth attempts');
    }
  }

  void recordSuccessfulAuth(String ip) {
    _failedAuthTimestamps.remove(ip);
  }
}

class CastidoDevServer {
  HttpServer? _server;
  String localIp = '127.0.0.1';
  final _CastidoRateLimiter _rateLimiter = _CastidoRateLimiter();
  final int port;
  final String adminToken;
  final String toolHookToken;
  final CastidoGuestManager guestManager;
  final CastidoProfileManager profileManager;

  final Map<String, dynamic> Function() getStatus;
  final Map<String, String> Function() getActiveThemeInfo;
  final Future<String?> Function(String rawJson) onApplyThemeJson;
  final Future<bool> Function(String presetFile) onApplyPreset;
  final Future<void> Function(String url) onApplyWallpaperUrl;
  final Future<void> Function(List<int> bytes) onUploadWallpaperBytes;
  final void Function(String? action, String? command) onAction;
  final Future<void> Function(CastidoThemeEntry entry) onActivateInstalledTheme;
  final Future<bool> Function(Map<String, dynamic> payload) onGuestMouse;
  final void Function(int dx, int dy) onGuestMouseFastMove;
  final Future<Map<String, dynamic>> Function(String channel, Map<String, dynamic> payload) onToolBus;
  final Future<List<int>?> Function(String? name, int? index, double opacity, String tintHex) getStyledAppIconBytes;
  final Future<Map<String, dynamic>> Function(List<dynamic> segments, bool asGuest) onExecuteBatch;

  CastidoDevServer({
    this.port = 2026,
    required this.adminToken,
    this.toolHookToken = '',
    required this.guestManager,
    required this.profileManager,
    required this.getStatus,
    required this.getActiveThemeInfo,
    required this.onApplyThemeJson,
    required this.onApplyPreset,
    required this.onApplyWallpaperUrl,
    required this.onUploadWallpaperBytes,
    required this.onAction,
    required this.onActivateInstalledTheme,
    required this.onGuestMouse,
    required this.onGuestMouseFastMove,
    required this.onToolBus,
    required this.getStyledAppIconBytes,
    required this.onExecuteBatch,
  });

  Future<void> start() async {
    localIp = await _findLocalIp();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server!.listen(_handleRequest);
      CastidoLogger.info('DevServer listening on http://$localIp:$port');
    } catch (e) {
      CastidoLogger.error('DevServer bind failed on port $port: $e');
    }
  }

  Future<String> _findLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  void _addCors(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type, X-Castido-Admin-Token, X-Castido-Guest-Token, X-Castido-Device-Id, X-Castido-Session-Token');
  }

  void _addGuestCsp(HttpResponse res) {
    res.headers.set('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0');
    res.headers.set('Pragma', 'no-cache');
    res.headers.set(
      'Content-Security-Policy',
      "default-src 'self' 'unsafe-inline' data:; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; connect-src 'self' ws: wss:; img-src 'self' data: https:; frame-ancestors 'none';",
    );
  }

  static bool _constantTimeEq(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  bool _isAdminAuthorized(HttpRequest req) {
    final devId = req.headers.value('x-castido-device-id');
    final sessTok = req.headers.value('x-castido-session-token');
    if (profileManager.isDeviceSessionValid(devId, sessTok)) {
      return true;
    }
    if (!profileManager.allowLegacyDevToken || adminToken.isEmpty) return false;
    final hdr = req.headers.value('x-castido-admin-token') ?? '';
    final authed = hdr.isNotEmpty && _constantTimeEq(hdr.trim(), adminToken.trim());
    if (!authed) {
      final clientIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';
      _rateLimiter.recordFailedAuth(clientIp);
    }
    return authed;
  }

  Future<void> _sendForbiddenAdmin(HttpResponse res) async {
    res.statusCode = HttpStatus.forbidden;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode({'ok': false, 'error': 'Admin token required'}));
  }

  bool _isAllowedWsOrigin(HttpRequest req) {
    final origin = (req.headers.value('origin') ?? '').trim();
    if (origin.isEmpty) return true;
    try {
      final oUri = Uri.parse(origin);
      final hostHdr = (req.headers.value('host') ?? '').split(':').first.trim().toLowerCase();
      final oHost = oUri.host.trim().toLowerCase();
      return oHost == hostHdr || oHost == '127.0.0.1' || oHost == 'localhost' || oHost == localIp.toLowerCase();
    } catch (_) {
      return false;
    }
  }

  bool _isWithinDir(String baseDir, File target) {
    try {
      final root = Directory(baseDir).resolveSymbolicLinksSync();
      final resolved = target.resolveSymbolicLinksSync();
      return resolved == root || resolved.startsWith('$root${Platform.pathSeparator}');
    } catch (_) {
      return false;
    }
  }

  static const String _guestSdkJs = r'''
(function () {
  const params = new URLSearchParams(window.location.search);
  let token = params.get('token');
  if (token) {
    localStorage.setItem('castido_guest_token', token);
    history.replaceState({}, document.title, window.location.pathname);
  } else {
    token = localStorage.getItem('castido_guest_token') || '';
  }

  function hdrs() {
    return { 'Content-Type': 'application/json', 'X-Castido-Guest-Token': token };
  }

  const listeners = [];
  let lastStatus = null;

  async function refreshStatus() {
    if (!token) {
      const err = { ok: false, error: 'No Guest Token' };
      lastStatus = err;
      listeners.forEach(fn => fn(err));
      return err;
    }
    try {
      const r = await fetch('/api/guest/status', { headers: hdrs() });
      const d = await r.json();
      lastStatus = d;
      listeners.forEach(fn => fn(d));
      return d;
    } catch (e) {
      const err = { ok: false, error: 'TV Offline' };
      lastStatus = err;
      listeners.forEach(fn => fn(err));
      return err;
    }
  }

  window.CastidoGuest = {
    getToken: () => token,
    getStatus: refreshStatus,
    onStatus: (fn) => {
      listeners.push(fn);
      if (lastStatus) fn(lastStatus);
    },
    nav: async (dir) => {
      const r = await fetch('/api/guest/action', { method: 'POST', headers: hdrs(), body: JSON.stringify({ action: dir }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    vol: async (act) => {
      const r = await fetch('/api/guest/action', { method: 'POST', headers: hdrs(), body: JSON.stringify({ action: act }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    typeText: async (text) => {
      const r = await fetch('/api/guest/keyboard', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'text', value: text }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    backspace: async () => {
      const r = await fetch('/api/guest/keyboard', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'backspace', value: '' }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    enter: async () => {
      const r = await fetch('/api/guest/keyboard', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'enter', value: '' }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    sendExternal: async (text) => {
      const r = await fetch('/api/guest/keyboard', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'send', value: text }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    clearText: async () => {
      const r = await fetch('/api/guest/keyboard', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'clear', value: '' }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    switchTheme: async (id) => {
      const r = await fetch('/api/guest/preset', { method: 'POST', headers: hdrs(), body: JSON.stringify({ id: id }) });
      return r.json();
    },
    setWallpaper: async (url) => {
      const r = await fetch('/api/guest/wallpaper', { method: 'POST', headers: hdrs(), body: JSON.stringify({ url: url }) });
      return r.json();
    },
    runBatch: async (segments) => {
      const r = await fetch('/api/guest/batch', { method: 'POST', headers: hdrs(), body: JSON.stringify({ segments: segments }) });
      return r.json();
    },
    goHome: async () => {
      const r = await fetch('/api/guest/action', { method: 'POST', headers: hdrs(), body: JSON.stringify({ action: 'home' }) });
      return r.json();
    },
    moveMouse: async (dx, dy) => {
      if (window.__castidoMouseWs && window.__castidoMouseWs.readyState === 1) {
        window.__castidoMouseWs.send('m:' + Math.round(dx) + ',' + Math.round(dy));
        return { ok: true };
      }
      const r = await fetch('/api/guest/mouse', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'move', dx: dx, dy: dy }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    connectMouseWs: () => {
      try {
        if (window.__castidoMouseWs && window.__castidoMouseWs.readyState <= 1) return;
        const proto = location.protocol === 'https:' ? 'wss://' : 'ws://';
        window.__castidoMouseWs = new WebSocket(proto + location.host + '/ws/guest_mouse?token=' + encodeURIComponent(token));
      } catch (_) {}
    },
    click: async () => {
      const r = await fetch('/api/guest/mouse', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'click', button: 1 }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    doubleClick: async () => {
      const r = await fetch('/api/guest/mouse', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'click', button: 1, double: true }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    rightClick: async () => {
      const r = await fetch('/api/guest/mouse', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'click', button: 3 }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    },
    scroll: async (dir) => {
      const r = await fetch('/api/guest/mouse', { method: 'POST', headers: hdrs(), body: JSON.stringify({ kind: 'scroll', dir: dir }) });
      if (r.status === 403) refreshStatus();
      return r.json();
    }
  };

  refreshStatus();
  setInterval(refreshStatus, 5000);
})();
''';

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    _addCors(res);

    if (req.method == 'OPTIONS') {
      res.statusCode = HttpStatus.ok;
      await res.close();
      return;
    }

    final clientIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';
    if (!_rateLimiter.isIpAllowed(clientIp)) {
      res.statusCode = HttpStatus.tooManyRequests;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'ok': false, 'error': 'Too Many Requests / IP temporarily locked'}));
      await res.close();
      return;
    }
    final path = req.uri.path;
    CastidoLogger.info('HTTP ${req.method} $path from $clientIp');

    if (path == '/ws/guest_mouse') {
      final tok = req.uri.queryParameters['token'] ?? req.headers.value('x-castido-guest-token');
      final allowAnyInput = guestManager.config.allowTouchpad || guestManager.config.allowKeyboard;
      if (!guestManager.isTokenValid(tok) || !allowAnyInput || !_isAllowedWsOrigin(req) || !WebSocketTransformer.isUpgradeRequest(req)) {
        if (!guestManager.isTokenValid(tok)) _rateLimiter.recordFailedAuth(clientIp);
        res.statusCode = HttpStatus.forbidden;
        await res.close();
        return;
      }
      try {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen((msg) {
          if (!guestManager.config.enabled || (!guestManager.config.allowTouchpad && !guestManager.config.allowKeyboard)) {
            ws.close();
            return;
          }
          final s = msg.toString();
          if (s.startsWith('m:')) {
            if (!guestManager.config.allowTouchpad) return;
            final parts = s.substring(2).split(',');
            if (parts.length == 2) {
              final dx = int.tryParse(parts[0]) ?? 0;
              final dy = int.tryParse(parts[1]) ?? 0;
              if (dx != 0 || dy != 0) onGuestMouseFastMove(dx, dy);
            }
          } else if (s.startsWith('s:')) {
            if (!guestManager.config.allowTouchpad) return;
            final dir = s.substring(2).trim().toLowerCase() == 'up' ? 'up' : 'down';
            // Route through onGuestMouse so strict RBAC window isolation is enforced on scroll!
            onGuestMouse({'kind': 'scroll', 'dir': dir});
          } else if (s.startsWith('k:')) {
            if (!guestManager.config.allowKeyboard) return;
            if (s.startsWith('k:t:')) {
              final ch = s.substring(4).replaceAll(RegExp(r"[\x00-\x1F\x7F]"), '');
              final bounded = ch.length > 64 ? ch.substring(0, 64) : ch;
              if (bounded.isNotEmpty) {
                onAction('guest_key_text', bounded);
              }
            } else if (s == 'k:b') {
              onAction('guest_key_backspace', '');
            } else if (s == 'k:e') {
              onAction('guest_key_enter', '');
            }
          }
        });
      } catch (_) {}
      return;
    }

    try {
      if (req.method == 'GET' && path == '/guest_sdk.js') {
        _addGuestCsp(res);
        res.headers.contentType = ContentType('application', 'javascript', charset: 'utf-8');
        res.write(_guestSdkJs);
      } else if (req.method == 'GET' && path == '/guest') {
        _addGuestCsp(res);
        final info = getActiveThemeInfo();
        final baseDir = info['baseDir'] ?? '';
        final guestPage = info['guestPage'] ?? 'guest_portal.html';
        File? customFile;
        if (baseDir.isNotEmpty &&
            guestPage.isNotEmpty &&
            !guestPage.contains('..') &&
            !guestPage.contains('\\') &&
            !guestPage.startsWith('/')) {
          final candidate = File('$baseDir${Platform.pathSeparator}$guestPage');
          if (await candidate.exists() && _isWithinDir(baseDir, candidate)) {
            customFile = candidate;
          }
        }

        final targetFile = customFile ?? File(resolveCastidoPath('web_portal/guest.html'));
        if (await targetFile.exists()) {
          String html = await targetFile.readAsString();
          if (customFile != null && !html.contains('/guest_sdk.js')) {
            if (html.contains('</body>')) {
              html = html.replaceFirst('</body>', '<script src="/guest_sdk.js"></script></body>');
            } else {
              html = '$html<script src="/guest_sdk.js"></script>';
            }
          }
          res.headers.contentType = ContentType.html;
          res.write(html);
        } else {
          res.statusCode = HttpStatus.notFound;
          res.write('guest.html not found');
        }
      } else if (req.method == 'GET' && path.startsWith('/guest_assets/')) {
        _addGuestCsp(res);
        final rel = path.substring('/guest_assets/'.length);
        final info = getActiveThemeInfo();
        final baseDir = info['baseDir'] ?? '';
        if (baseDir.isEmpty || rel.isEmpty || rel.contains('..') || rel.contains('\\') || rel.startsWith('/')) {
          res.statusCode = HttpStatus.forbidden;
          res.write('Forbidden');
        } else {
          final f = File('$baseDir${Platform.pathSeparator}$rel');
          final lower = rel.toLowerCase();
          final okExt = lower.endsWith('.css') ||
              lower.endsWith('.png') ||
              lower.endsWith('.jpg') ||
              lower.endsWith('.jpeg') ||
              lower.endsWith('.webp');
          if (!okExt || !await f.exists() || !_isWithinDir(baseDir, f)) {
            res.statusCode = HttpStatus.notFound;
            res.write('Not Found');
          } else {
            if (lower.endsWith('.css')) res.headers.contentType = ContentType('text', 'css', charset: 'utf-8');
            if (lower.endsWith('.png')) res.headers.contentType = ContentType('image', 'png');
            if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) res.headers.contentType = ContentType('image', 'jpeg');
            if (lower.endsWith('.webp')) res.headers.contentType = ContentType('image', 'webp');
            await res.addStream(f.openRead());
          }
        }
      } else if (req.method == 'POST' && path == '/api/tools/bus') {
        res.headers.contentType = ContentType.json;
        final isLoopback = req.connectionInfo?.remoteAddress.isLoopback == true;
        final providedTok = req.headers.value('x-castido-tool-token') ?? '';
        final toolAuthed = isLoopback && toolHookToken.isNotEmpty && providedTok == toolHookToken;
        if (!toolAuthed && !_isAdminAuthorized(req)) {
          res.statusCode = HttpStatus.forbidden;
          CastidoLogger.warn('Security: Unauthorized /api/tools/bus call rejected (403)');
          res.write(jsonEncode({'ok': false, 'error': 'Tool Hook Token or Admin Auth required'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          if (body.length > 65536) {
            res.statusCode = HttpStatus.requestEntityTooLarge;
            res.write(jsonEncode({'ok': false, 'error': 'Tool Bus payload too large'}));
          } else {
            final data = jsonDecode(body);
            final channel = (data is Map ? (data['channel'] ?? '') : '').toString().trim();
            final payload = (data is Map && data['payload'] is Map)
                ? Map<String, dynamic>.from(data['payload'] as Map)
                : <String, dynamic>{};
            final result = await onToolBus(channel, payload);
            if (result['ok'] != true) res.statusCode = HttpStatus.forbidden;
            res.write(jsonEncode(result));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/batch') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) {
          _rateLimiter.recordFailedAuth(clientIp);
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Guest session disabled or expired'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final segs = (data is Map && data['segments'] is List) ? data['segments'] as List : <dynamic>[];
          final result = await onExecuteBatch(segs, true);
          if (result['ok'] != true) res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode(result));
        }
      } else if (req.method == 'POST' && path == '/api/admin/batch') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final segs = (data is Map && data['segments'] is List) ? data['segments'] as List : <dynamic>[];
          final result = await onExecuteBatch(segs, false);
          if (result['ok'] != true) res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode(result));
        }
      } else if (req.method == 'GET' && path == '/api/guest/status') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
        if (!guestManager.isTokenValid(tok)) {
          _rateLimiter.recordFailedAuth(clientIp);
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Guest session disabled or expired'}));
        } else {
          final cfg = guestManager.config;
          final themes = cfg.allowThemes
              ? CastidoThemeVault.scanAll().map((t) => {'id': t.id, 'name': t.name}).toList()
              : [];
          res.write(jsonEncode({
            'ok': true,
            'themeName': getStatus()['themeName'],
            'permissions': {
              'allowDpad': cfg.allowDpad,
              'allowKeyboard': cfg.allowKeyboard,
              'allowVolume': cfg.allowVolume,
              'allowThemes': cfg.allowThemes,
              'allowWallpaper': cfg.allowWallpaper,
              'allowTouchpad': cfg.allowTouchpad,
            },
            'themes': themes,
          }));
        }
      } else if (req.method == 'POST' && path == '/api/guest/action') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) {
          _rateLimiter.recordFailedAuth(clientIp);
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Guest session disabled or expired'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final act = (data['action'] ?? '').toString().toLowerCase();
          final cfg = guestManager.config;
          const dpadActs = {'up', 'down', 'left', 'right', 'select', 'home', 'back'};
          const volActs = {'vol_up', 'vol_down', 'vol_mute'};
          if (dpadActs.contains(act) && cfg.allowDpad) {
            onAction('guest_dpad_$act', null);
            res.write(jsonEncode({'ok': true}));
          } else if (volActs.contains(act) && cfg.allowVolume) {
            onAction(act, null);
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.forbidden;
            res.write(jsonEncode({'ok': false, 'error': 'Action not permitted for guests'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/mouse') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) _rateLimiter.recordFailedAuth(clientIp);
        if (!guestManager.isTokenValid(tok) || !guestManager.config.allowTouchpad) {
          res.statusCode = HttpStatus.forbidden;
          CastidoLogger.warn('Security: Guest Mouse/Touchpad disabled by Admin (403)');
          res.write(jsonEncode({'ok': false, 'error': 'Virtual Touchpad disabled by Admin'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          if (data is Map<String, dynamic>) {
            final ok = await onGuestMouse(data);
            if (ok) {
              res.write(jsonEncode({'ok': true}));
            } else {
              res.statusCode = HttpStatus.forbidden;
              res.write(jsonEncode({'ok': false, 'error': 'Permission Denied: Protected Admin/System Zone'}));
            }
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Invalid payload'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/admin/input') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final kind = (data['kind'] ?? '').toString().toLowerCase();
          if (kind == 'mouse_move') {
            final dx = ((data['dx'] as num?)?.round() ?? 0).clamp(-600, 600);
            final dy = ((data['dy'] as num?)?.round() ?? 0).clamp(-600, 600);
            await Process.run('xdotool', ['mousemove_relative', '--', '$dx', '$dy']);
            res.write(jsonEncode({'ok': true}));
          } else if (kind == 'mouse_click') {
            final btn = ((data['button'] as num?)?.toInt() ?? 1).clamp(1, 3);
            final dbl = data['double'] == true;
            await Process.run('xdotool', ['click', if (dbl) ...['--repeat', '2'], '$btn']);
            res.write(jsonEncode({'ok': true}));
          } else if (kind == 'mouse_scroll') {
            final btn = (data['dir'] ?? 'down').toString().toLowerCase() == 'up' ? '4' : '5';
            await Process.run('xdotool', ['click', btn]);
            res.write(jsonEncode({'ok': true}));
          } else if (kind == 'key') {
            final key = (data['key'] ?? '').toString().trim();
            if (RegExp(r'^[a-zA-Z0-9_+-]+$').hasMatch(key) && key.length <= 32) {
              await Process.run('xdotool', ['key', '--clearmodifiers', key]);
              res.write(jsonEncode({'ok': true}));
            } else {
              res.statusCode = HttpStatus.badRequest;
              res.write(jsonEncode({'ok': false, 'error': 'Invalid key name'}));
            }
          } else if (kind == 'type') {
            final txt = (data['text'] ?? '').toString().replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
            final bounded = txt.length > 200 ? txt.substring(0, 200) : txt;
            if (bounded.isNotEmpty) {
              await Process.run('xdotool', ['type', '--clearmodifiers', '--', bounded]);
            }
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Unknown admin input kind'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/keyboard') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) _rateLimiter.recordFailedAuth(clientIp);
        if (!guestManager.isTokenValid(tok) || !guestManager.config.allowKeyboard) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Keyboard disabled for guests'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final kind = (data['kind'] ?? 'text').toString().toLowerCase();
          final rawVal = (data['value'] ?? '').toString();
          final cleanVal = rawVal.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
          final bounded = cleanVal.length > 120 ? cleanVal.substring(0, 120) : cleanVal;
          if (const {'text', 'backspace', 'enter', 'clear', 'send'}.contains(kind)) {
            onAction('guest_key_$kind', bounded);
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Invalid keyboard action'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/preset') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) _rateLimiter.recordFailedAuth(clientIp);
        if (!guestManager.isTokenValid(tok) || !guestManager.config.allowThemes) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Theme switching disabled for guests'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final tid = (data['id'] ?? '').toString();
          final match = CastidoThemeVault.scanAll().cast<CastidoThemeEntry?>().firstWhere(
                (e) => e?.id == tid,
                orElse: () => null,
              );
          if (match == null) {
            res.statusCode = HttpStatus.notFound;
            res.write(jsonEncode({'ok': false, 'error': 'Theme not found'}));
          } else {
            await onActivateInstalledTheme(match);
            res.write(jsonEncode({'ok': true}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/wallpaper') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token');
        if (!guestManager.isTokenValid(tok)) _rateLimiter.recordFailedAuth(clientIp);
        if (!guestManager.isTokenValid(tok) || !guestManager.config.allowWallpaper) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Wallpaper disabled for guests'}));
        } else if (getActiveThemeInfo()['wallpaperLocked'] == 'true') {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Default UI wallpaper is fixed and locked'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final u = (data['url'] ?? '').toString().trim();
          if (u.startsWith('http://') || u.startsWith('https://')) {
            await onApplyWallpaperUrl(u);
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Only http/https URL allowed'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/profile/pair') {
        res.headers.contentType = ContentType.json;
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        final out = await profileManager.handlePairRequest(
          deviceId: (data['deviceId'] ?? '').toString(),
          deviceName: (data['deviceName'] ?? '').toString(),
          publicKeyBase64: (data['publicKeyBase64'] ?? '').toString(),
          pairingCode: (data['pairingCode'] ?? '').toString(),
          handshakeProofBase64: (data['handshakeProofBase64'] ?? '').toString(),
          adminPassword: (data['adminPassword'] ?? '').toString(),
        );
                if (out['ok'] != true) {
          res.statusCode = HttpStatus.forbidden;
          _rateLimiter.recordFailedAuth(clientIp);
        } else {
          _rateLimiter.recordSuccessfulAuth(clientIp);
        }
        res.write(jsonEncode(out));
      } else if (req.method == 'GET' && path == '/api/profile/challenge') {
        res.headers.contentType = ContentType.json;
        final devId = req.uri.queryParameters['deviceId'] ?? '';
        final nonce = profileManager.issueChallenge(devId);
        if (nonce == null) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Device not paired'}));
        } else {
          res.write(jsonEncode({'ok': true, 'nonce': nonce, 'tvId': profileManager.tvId}));
        }
      } else if (req.method == 'POST' && path == '/api/profile/verify') {
        res.headers.contentType = ContentType.json;
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        final out = await profileManager.verifyChallenge(
          deviceId: (data['deviceId'] ?? '').toString(),
          nonce: (data['nonce'] ?? '').toString(),
          signatureBase64: (data['signatureBase64'] ?? '').toString(),
        );
                if (out['ok'] != true) {
          res.statusCode = HttpStatus.forbidden;
          _rateLimiter.recordFailedAuth(clientIp);
        } else {
          _rateLimiter.recordSuccessfulAuth(clientIp);
        }
        res.write(jsonEncode(out));
      } else if (req.method == 'POST' && path == '/api/profile/logout') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final devId = req.headers.value('x-castido-device-id') ?? '';
          if (devId.isNotEmpty) {
            await profileManager.revokeDevice(devId);
          }
          res.write(jsonEncode({'ok': true}));
        }
      } else if (req.method == 'GET' && path == '/api/app_icon') {
        if (req.connectionInfo?.remoteAddress.isLoopback != true) {
          res.statusCode = HttpStatus.forbidden;
          res.write('Loopback only');
        } else {
          final qName = req.uri.queryParameters['name'];
          final qIdx = int.tryParse(req.uri.queryParameters['index'] ?? '');
          final qOp = (double.tryParse(req.uri.queryParameters['opacity'] ?? '1.0') ?? 1.0).clamp(0.05, 1.0);
          final qTint = (req.uri.queryParameters['tint'] ?? '').trim();
          final bytes = await getStyledAppIconBytes(qName, qIdx, qOp, qTint);
          if (bytes == null || bytes.isEmpty) {
            res.statusCode = HttpStatus.notFound;
          } else {
            res.headers.contentType = ContentType('image', 'png');
            res.headers.set('Cache-Control', 'no-cache, no-store, must-revalidate');
            res.add(bytes);
          }
        }
      } else if (req.method == 'GET' && path == '/api/status') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          ...getStatus(),
          'ip': localIp,
          'port': port,
        }));
      } else if (req.method == 'GET' && path == '/api/themes') {
        res.headers.contentType = ContentType.json;
        final dir = Directory(resolveCastidoPath('themes'));
        List<String> files = [];
        if (await dir.exists()) {
          files = dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json'))
              .map((f) => f.uri.pathSegments.last)
              .toList()
            ..sort();
        }
        res.write(jsonEncode({'presets': files}));
      } else if (req.method == 'POST' && path == '/api/theme/install') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final budget = await CastidoThemeInstaller.computeDynamicBudget();
          final tmpZip = File('${CastidoThemeVault.vaultRoot}/.upload_${DateTime.now().millisecondsSinceEpoch}.zip');
          if (!await tmpZip.parent.exists()) await tmpZip.parent.create(recursive: true);
          final sink = tmpZip.openWrite();
          int received = 0;
          bool aborted = false;
          try {
            await for (final chunk in req) {
              received += chunk.length;
              if (received > budget.maxExtractBytes) {
                aborted = true;
                break;
              }
              sink.add(chunk);
            }
            await sink.close();
            if (aborted) {
              if (await tmpZip.exists()) await tmpZip.delete();
              res.statusCode = HttpStatus.requestEntityTooLarge;
              res.write(jsonEncode({'ok': false, 'error': 'Upload exceeded system budget'}));
            } else {
              final result = await CastidoThemeInstaller.installFromZipFile(tmpZip.path);
              if (await tmpZip.exists()) await tmpZip.delete();
              if (!result.ok) {
                res.statusCode = HttpStatus.badRequest;
                res.write(jsonEncode({'ok': false, 'error': result.message}));
              } else {
                if (req.uri.queryParameters['activate'] == 'true' && result.entry != null) {
                  await onActivateInstalledTheme(result.entry!);
                }
                res.write(jsonEncode({
                  'ok': true,
                  'message': result.message,
                  'themeId': result.entry?.id,
                  'themeName': result.entry?.name,
                }));
              }
            }
          } catch (err) {
            try { await sink.close(); } catch (_) {}
            if (await tmpZip.exists()) await tmpZip.delete();
            res.statusCode = HttpStatus.internalServerError;
            res.write(jsonEncode({'ok': false, 'error': err.toString()}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/script') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final fileName = (data['file'] ?? '').toString().trim();
          final code = (data['code'] ?? '').toString();
          if (!RegExp(r'^[a-zA-Z0-9_\-]+\.dart$').hasMatch(fileName)) {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Invalid script filename (use name.dart)'}));
          } else {
            final report = CastidoSecurityGuard.scanScript(code);
            if (!report.isSafe) {
              res.statusCode = HttpStatus.forbidden;
              res.write(jsonEncode({'ok': false, 'error': report.violations.join('; ')}));
            } else {
              final dir = Directory(resolveCastidoPath('scripts'));
              if (!await dir.exists()) await dir.create(recursive: true);
              await File(resolveCastidoPath('scripts/$fileName')).writeAsString(code);
              CastidoLogger.success('Script saved via API: scripts/$fileName');
              if (data['reload'] == true) onAction('reload', null);
              res.write(jsonEncode({'ok': true, 'path': 'scripts/$fileName'}));
            }
          }
        }
      } else if (req.method == 'POST' && path == '/api/theme') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final err = await onApplyThemeJson(body);
          if (err == null) {
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': err}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/preset') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final ok = await onApplyPreset(data['file'] ?? '');
          res.write(jsonEncode({'ok': ok}));
        }
      } else if (req.method == 'POST' && path == '/api/wallpaper') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else if (getActiveThemeInfo()['wallpaperLocked'] == 'true') {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Default UI wallpaper is fixed and locked'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final u = (data['url'] ?? '').toString().trim();
          if (u.startsWith('http://') || u.startsWith('https://')) {
            await onApplyWallpaperUrl(u);
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.badRequest;
            res.write(jsonEncode({'ok': false, 'error': 'Only http/https URL allowed'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/wallpaper/upload') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else if (getActiveThemeInfo()['wallpaperLocked'] == 'true') {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Default UI wallpaper is fixed and locked'}));
        } else {
          final bytes = await req.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
          await onUploadWallpaperBytes(bytes);
          res.write(jsonEncode({'ok': true}));
        }
      } else if (req.method == 'POST' && path == '/api/action') {
        res.headers.contentType = ContentType.json;
        if (!_isAdminAuthorized(req)) {
          await _sendForbiddenAdmin(res);
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          onAction(data['action']?.toString(), data['command']?.toString());
          res.write(jsonEncode({'ok': true}));
        }
      } else if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        final htmlFile = File(resolveCastidoPath('web_portal/index.html'));
        if (await htmlFile.exists()) {
          res.headers.contentType = ContentType.html;
          res.write(await htmlFile.readAsString());
        } else {
          res.statusCode = HttpStatus.notFound;
          res.write('Castido Dev API is running on :$port.');
        }
      } else {
        res.statusCode = HttpStatus.notFound;
        res.write('Not Found');
      }
    } catch (e) {
      CastidoLogger.error('HTTP Error ($path): $e');
      res.statusCode = HttpStatus.internalServerError;
      res.write(jsonEncode({'error': e.toString()}));
    }

    await res.close();
  }

  void stop() {
    _server?.close(force: true);
  }
}
