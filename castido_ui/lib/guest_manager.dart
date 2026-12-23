import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'app_paths.dart';
import 'castido_logger.dart';

class CastidoGuestConfig {
  bool enabled;
  String guestToken;
  String wifiSsid;
  String wifiPassword;
  bool allowDpad;
  bool allowVolume;
  bool allowThemes;
  bool allowWallpaper;
  bool allowKeyboard;
  bool allowTouchpad;
  bool allowShareQr;
  List<String> allowedApps;

  CastidoGuestConfig({
    this.enabled = false,
    required this.guestToken,
    this.wifiSsid = '',
    this.wifiPassword = '',
    this.allowDpad = true,
    this.allowVolume = true,
    this.allowThemes = false,
    this.allowWallpaper = false,
    this.allowKeyboard = true,
    this.allowTouchpad = false,
    this.allowShareQr = true,
    this.allowedApps = const ['YouTube', 'Browser', 'Media', 'Files', 'Facebook', 'Instagram'],
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'guestToken': guestToken,
        'wifiSsid': wifiSsid,
        'wifiPassword': wifiPassword,
        'allowDpad': allowDpad,
        'allowVolume': allowVolume,
        'allowThemes': allowThemes,
        'allowWallpaper': allowWallpaper,
        'allowKeyboard': allowKeyboard,
        'allowTouchpad': allowTouchpad,
        'allowShareQr': allowShareQr,
        'allowedApps': allowedApps,
      };

  factory CastidoGuestConfig.fromJson(Map<String, dynamic> j) {
    return CastidoGuestConfig(
      enabled: j['enabled'] == true,
      guestToken: (j['guestToken'] ?? '').toString(),
      wifiSsid: (j['wifiSsid'] ?? '').toString(),
      wifiPassword: (j['wifiPassword'] ?? '').toString(),
      allowDpad: j['allowDpad'] != false,
      allowVolume: j['allowVolume'] != false,
      allowThemes: j['allowThemes'] == true,
      allowWallpaper: j['allowWallpaper'] == true,
      allowKeyboard: j['allowKeyboard'] != false,
      allowTouchpad: j['allowTouchpad'] == true,
      allowShareQr: j['allowShareQr'] != false,
      allowedApps: (j['allowedApps'] is List)
          ? (j['allowedApps'] as List).map((e) => e.toString()).toList()
          : const ['YouTube', 'Browser', 'Media', 'Files', 'Facebook', 'Instagram'],
    );
  }
}

class CastidoGuestManager {
  CastidoGuestConfig config = CastidoGuestConfig(guestToken: _genToken());

  static String _genToken() {
    final rnd = math.Random.secure();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(16, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  static bool _constantTimeEq(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  File get _cfgFile => File(resolveCastidoPath('guest_config.json'));

  Future<void> init() async {
    try {
      if (await _cfgFile.exists()) {
        final raw = jsonDecode(await _cfgFile.readAsString());
        if (raw is Map<String, dynamic>) {
          config = CastidoGuestConfig.fromJson(raw);
        }
      }
      if (config.guestToken.trim().isEmpty) {
        config.guestToken = _genToken();
      }
      if (config.wifiSsid.trim().isEmpty) {
        config.wifiSsid = await detectActiveWifiSsid();
      }
      await save();
      if (config.enabled) {
        CastidoLogger.info('Guest Mode restored ON (Persist across reboot)');
      }
    } catch (e) {
      CastidoLogger.warn('Guest config init fallback: $e');
    }
  }

  Future<void> save() async {
    try {
      await _cfgFile.writeAsString(jsonEncode(config.toJson()));
    } catch (_) {}
  }

  Future<String> detectActiveWifiSsid() async {
    try {
      final res = await Process.run('nmcli', ['-t', '-f', 'active,ssid', 'dev', 'wifi']);
      if (res.exitCode == 0) {
        for (final line in res.stdout.toString().split('\n')) {
          if (line.startsWith('yes:')) {
            return line.substring(4).trim();
          }
        }
      }
    } catch (_) {}
    return '';
  }

  Future<void> setEnabled(bool enabled) async {
    config.enabled = enabled;
    if (enabled && config.wifiSsid.trim().isEmpty) {
      config.wifiSsid = await detectActiveWifiSsid();
    }
    await save();
    CastidoLogger.info(enabled ? 'Guest Mode ENABLED' : 'Guest Mode DISABLED');
  }

  Future<void> rotateToken() async {
    config.guestToken = _genToken();
    await save();
    CastidoLogger.warn('Guest Token Rotated (All previous guests kicked)');
  }

  Future<void> updatePermissions({
    bool? allowDpad,
    bool? allowVolume,
    bool? allowThemes,
    bool? allowWallpaper,
    bool? allowKeyboard,
    bool? allowTouchpad,
    bool? allowShareQr,
    List<String>? allowedApps,
  }) async {
    if (allowDpad != null) config.allowDpad = allowDpad;
    if (allowVolume != null) config.allowVolume = allowVolume;
    if (allowThemes != null) config.allowThemes = allowThemes;
    if (allowWallpaper != null) config.allowWallpaper = allowWallpaper;
    if (allowKeyboard != null) config.allowKeyboard = allowKeyboard;
    if (allowTouchpad != null) config.allowTouchpad = allowTouchpad;
    if (allowShareQr != null) config.allowShareQr = allowShareQr;
    if (allowedApps != null) config.allowedApps = List<String>.from(allowedApps);
    await save();
  }

  Future<void> updateWifiInfo(String ssid, String password) async {
    config.wifiSsid = ssid.trim();
    config.wifiPassword = password;
    await save();
  }

  bool isAppAllowed(String appName) {
    final clean = appName.trim().toLowerCase();
    if (clean.isEmpty) return false;
    return config.allowedApps.any((a) => a.trim().toLowerCase() == clean);
  }

  bool isTokenValid(String? token) {
    if (!config.enabled) return false;
    if (token == null || token.trim().isEmpty) return false;
    return _constantTimeEq(token.trim(), config.guestToken.trim());
  }

  String buildGuestRemoteUrl(String ip, int port) {
    return 'http://$ip:$port/guest?token=${config.guestToken}';
  }

  String _escapeWifi(String v) => v.replaceAll('\\', '\\\\').replaceAll(';', '\;').replaceAll(':', '\:');

  String buildWifiQrPayload() {
    if (config.wifiSsid.trim().isEmpty) return '';
    final s = _escapeWifi(config.wifiSsid.trim());
    final p = _escapeWifi(config.wifiPassword);
    if (p.isEmpty) return 'WIFI:T:nopass;S:$s;;';
    return 'WIFI:T:WPA;S:$s;P:$p;;';
  }
}
