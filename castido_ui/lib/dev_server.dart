import 'dart:convert';
import 'dart:io';
import 'app_paths.dart';
import 'castido_logger.dart';
import 'security_guard.dart';
import 'theme_installer.dart';
import 'theme_vault.dart';
import 'guest_manager.dart';

class CastidoDevServer {
  HttpServer? _server;
  String localIp = '127.0.0.1';
  final int port;
  final String adminToken;
  final CastidoGuestManager guestManager;

  final Map<String, dynamic> Function() getStatus;
  final Future<String?> Function(String rawJson) onApplyThemeJson;
  final Future<bool> Function(String presetFile) onApplyPreset;
  final Future<void> Function(String url) onApplyWallpaperUrl;
  final Future<void> Function(List<int> bytes) onUploadWallpaperBytes;
  final void Function(String? action, String? command) onAction;
  final Future<void> Function(CastidoThemeEntry entry) onActivateInstalledTheme;

  CastidoDevServer({
    this.port = 2026,
    required this.adminToken,
    required this.guestManager,
    required this.getStatus,
    required this.onApplyThemeJson,
    required this.onApplyPreset,
    required this.onApplyWallpaperUrl,
    required this.onUploadWallpaperBytes,
    required this.onAction,
    required this.onActivateInstalledTheme,
  });

  Future<void> start() async {
    localIp = await _findLocalIp();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server!.listen(_handleRequest);
    } catch (_) {
      // Port already in use or permission issue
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
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type, X-Castido-Admin-Token, X-Castido-Guest-Token');
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    _addCors(res);

    if (req.method == 'OPTIONS') {
      res.statusCode = HttpStatus.ok;
      await res.close();
      return;
    }

    final path = req.uri.path;
    CastidoLogger.info('HTTP ${req.method} $path');

    try {
      if (req.method == 'GET' && path == '/guest') {
        final guestFile = File(resolveCastidoPath('web_portal/guest.html'));
        if (await guestFile.exists()) {
          res.headers.contentType = ContentType.html;
          res.write(await guestFile.readAsString());
        } else {
          res.statusCode = HttpStatus.notFound;
          res.write('guest.html not found');
        }
      } else if (req.method == 'GET' && path == '/api/guest/status') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
        if (!guestManager.isTokenValid(tok)) {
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
              'allowVolume': cfg.allowVolume,
              'allowThemes': cfg.allowThemes,
              'allowWallpaper': cfg.allowWallpaper,
              'allowKeyboard': cfg.allowKeyboard,
            },
            'themes': themes,
          }));
        }
      } else if (req.method == 'POST' && path == '/api/guest/action') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
        if (!guestManager.isTokenValid(tok)) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Guest session disabled or expired'}));
        } else {
          final body = await utf8.decoder.bind(req).join();
          final data = jsonDecode(body);
          final act = (data['action'] ?? '').toString().toLowerCase();
          final cfg = guestManager.config;
          const dpadActs = {'up', 'down', 'left', 'right', 'select'};
          const volActs = {'vol_up', 'vol_down', 'vol_mute'};
          if (dpadActs.contains(act) && cfg.allowDpad) {
            onAction(act, null);
            res.write(jsonEncode({'ok': true}));
          } else if (volActs.contains(act) && cfg.allowVolume) {
            onAction(act, null);
            res.write(jsonEncode({'ok': true}));
          } else {
            res.statusCode = HttpStatus.forbidden;
            res.write(jsonEncode({'ok': false, 'error': 'Action not permitted for guests'}));
          }
        }
      } else if (req.method == 'POST' && path == '/api/guest/keyboard') {
        res.headers.contentType = ContentType.json;
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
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
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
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
        final tok = req.headers.value('x-castido-guest-token') ?? req.uri.queryParameters['token'];
        if (!guestManager.isTokenValid(tok) || !guestManager.config.allowWallpaper) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Wallpaper disabled for guests'}));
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
        final tokenHdr = req.headers.value('x-castido-admin-token') ?? '';
        if (adminToken.isEmpty || tokenHdr != adminToken) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'Admin token required'}));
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
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        final fileName = (data['file'] ?? '').toString().trim();
        final code = (data['code'] ?? '').toString();
        res.headers.contentType = ContentType.json;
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
      } else if (req.method == 'POST' && path == '/api/theme') {
        final body = await utf8.decoder.bind(req).join();
        final err = await onApplyThemeJson(body);
        res.headers.contentType = ContentType.json;
        if (err == null) {
          res.write(jsonEncode({'ok': true}));
        } else {
          res.statusCode = HttpStatus.badRequest;
          res.write(jsonEncode({'ok': false, 'error': err}));
        }
      } else if (req.method == 'POST' && path == '/api/preset') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        final ok = await onApplyPreset(data['file'] ?? '');
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': ok}));
      } else if (req.method == 'POST' && path == '/api/wallpaper') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        await onApplyWallpaperUrl(data['url'] ?? '');
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true}));
      } else if (req.method == 'POST' && path == '/api/wallpaper/upload') {
        final bytes = await req.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        await onUploadWallpaperBytes(bytes);
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true}));
      } else if (req.method == 'POST' && path == '/api/action') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        onAction(data['action']?.toString(), data['command']?.toString());
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({'ok': true}));
      } else if (req.method == 'GET' && (path == '/' || path == '/index.html')) {
        // Serve External Editable Guest Web Portal (No Flutter Recompile Needed!)
        final htmlFile = File(resolveCastidoPath('web_portal/index.html'));
        if (await htmlFile.exists()) {
          res.headers.contentType = ContentType.html;
          res.write(await htmlFile.readAsString());
        } else {
          res.statusCode = HttpStatus.notFound;
          res.write('Castido Dev API is running on :$port. Place web_portal/index.html to enable Guest Web UI.');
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
