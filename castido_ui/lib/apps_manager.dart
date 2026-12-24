import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/material.dart';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'tools_store.dart';
import 'security_guard.dart';
import 'isolation_manager.dart';
import 'guest_manager.dart';

class CastidoInstalledApp {
  final String name;
  final String execCmd;
  final String desktopPath;
  final String categories;
  final String? iconName;
  final String? resolvedIconPath;

  CastidoInstalledApp({
    required this.name,
    required this.execCmd,
    required this.desktopPath,
    required this.categories,
    this.iconName,
    this.resolvedIconPath,
  });
}

class CastidoAppsConfig {
  List<String> hiddenFromHome;
  List<Map<String, dynamic>> pinnedApps;

  CastidoAppsConfig({
    required this.hiddenFromHome,
    required this.pinnedApps,
  });
}

class CastidoAppsManager {
  static String? pendingAptPrefill;
  static String? pendingAptAppName;
  static String? pendingAptIconPath;
  static String? pendingAptMessage;

  static void clearPendingPrefill() {
    pendingAptPrefill = null;
    pendingAptAppName = null;
    pendingAptIconPath = null;
    pendingAptMessage = null;
  }

  static List<String> _expandCategoryAliases(String rawCategory) {
    final t = rawCategory.trim().toLowerCase();
    if (t.isEmpty) return const [];
    const aliases = <String, List<String>>{
      'media': ['audiovideo', 'video', 'player'],
      'media player': ['audiovideo', 'video', 'player'],
      'mediaplayer': ['audiovideo', 'video', 'player'],
      'video': ['video', 'audiovideo', 'player'],
      'video player': ['video', 'audiovideo', 'player'],
      'movie': ['video', 'audiovideo', 'player'],
      'music': ['audio', 'audiovideo', 'music'],
      'audio': ['audio', 'audiovideo'],
      'audio player': ['audio', 'audiovideo'],
      'browser': ['webbrowser', 'network'],
      'web': ['webbrowser', 'network'],
      'web browser': ['webbrowser', 'network'],
      'internet': ['webbrowser', 'network'],
      'files': ['filemanager', 'system'],
      'file manager': ['filemanager', 'system'],
      'filemanager': ['filemanager', 'system'],
      'terminal': ['terminalemulator', 'system'],
      'console': ['terminalemulator', 'system'],
      'shell': ['terminalemulator', 'system'],
      'office': ['office'],
      'docs': ['office'],
      'documents': ['office'],
      'game': ['game'],
      'games': ['game'],
      'graphics': ['graphics'],
      'photo': ['graphics'],
      'image': ['graphics'],
      'settings': ['settings'],
      'preferences': ['settings'],
    };
    return aliases[t] ?? [t];
  }

  static String? defaultPackageForCategory(String rawCategory) {
    final t = rawCategory.trim().toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('media') || t.contains('video') || t == 'audiovideo' || t == 'movie') return 'vlc';
    if (t.contains('audio') || t.contains('music')) return 'vlc';
    if (t.contains('browser') || t == 'web' || t == 'webbrowser' || t == 'internet') return 'chromium';
    if (t.contains('file')) return 'thunar';
    if (t.contains('terminal') || t == 'console' || t == 'shell') return 'xfce4-terminal';
    if (t.contains('graphic') || t.contains('photo') || t.contains('image')) return 'gimp';
    if (t.contains('office') || t.contains('doc')) return 'libreoffice';
    return null;
  }

  static File get _usageFile => File(resolveCastidoPath('app_usage.json'));
  static Map<String, int>? _usageCache;

  static Map<String, int> loadUsageSync() {
    if (_usageCache != null) return _usageCache!;
    final Map<String, int> out = {};
    try {
      if (_usageFile.existsSync()) {
        final raw = jsonDecode(_usageFile.readAsStringSync());
        if (raw is Map) {
          raw.forEach((k, v) {
            final n = (v is num) ? v.toInt() : int.tryParse(v.toString()) ?? 0;
            if (n > 0) out[k.toString().toLowerCase()] = n;
          });
        }
      }
    } catch (_) {}
    _usageCache = out;
    return out;
  }

  static void recordAppUsage({String? appName, String? execCmd}) {
    try {
      final usage = Map<String, int>.from(loadUsageSync());
      final Set<String> keys = {};
      if (appName != null && appName.trim().isNotEmpty) {
        keys.add(appName.trim().toLowerCase());
      }
      if (execCmd != null && execCmd.trim().isNotEmpty) {
        final bin = execCmd.trim().split(RegExp(r'\s+')).first.split('/').last.toLowerCase();
        if (bin.isNotEmpty && !bin.startsWith('__') && bin != 'pkexec') {
          keys.add(bin);
        }
      }
      if (keys.isEmpty) return;
      for (final k in keys) {
        usage[k] = (usage[k] ?? 0) + 1;
      }
      _usageCache = usage;
      _usageFile.writeAsStringSync(jsonEncode(usage));
    } catch (_) {}
  }

  static int _usageScore(CastidoInstalledApp a, Map<String, int> usage) {
    final byName = usage[a.name.trim().toLowerCase()] ?? 0;
    final bin = a.execCmd.trim().split(RegExp(r'\s+')).first.split('/').last.toLowerCase();
    final byBin = bin.isNotEmpty ? (usage[bin] ?? 0) : 0;
    return byName > byBin ? byName : byBin;
  }

  /// Method 2: Category auto-discovery (Most-used first, then alphabetical order).
  static Future<CastidoInstalledApp?> findFirstInstalledByCategory(String category) async {
    final targets = _expandCategoryAliases(category);
    if (targets.isEmpty) return null;
    try {
      final apps = await scanDesktopAppsAsync();
      final usage = loadUsageSync();
      final List<CastidoInstalledApp> preferred = [];
      final List<CastidoInstalledApp> fallback = [];
      final Set<String> seen = {};

      for (final target in targets) {
        for (final a in apps) {
          final ex = a.execCmd.toLowerCase();
          if (ex.contains('apt://') || ex.startsWith('xdg-open apt:')) continue;
          final cats = a.categories.toLowerCase();
          if (!cats.contains(target)) continue;
          final key = '${a.name}::${a.execCmd}';
          if (!seen.add(key)) continue;
          if (target != 'audiovideo' || cats.contains('player') || cats.contains('video')) {
            preferred.add(a);
          } else {
            fallback.add(a);
          }
        }
      }

      final pool = preferred.isNotEmpty ? preferred : fallback;
      if (pool.isEmpty) return null;
      pool.sort((a, b) {
        final sA = _usageScore(a, usage);
        final sB = _usageScore(b, usage);
        if (sA != sB) return sB.compareTo(sA);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return pool.first;
    } catch (_) {}
    return null;
  }

  /// Ethical, multi-purpose Built-in OS App Registry (NO movie-only / haram defaults).
  /// Theme designers can simply write {"ref": "youtube"} without bundling icons or package names.
  static const Map<String, Map<String, String>> builtInRegistry = {
    'youtube': {
      'name': 'YouTube',
      'icon': 'youtube',
      'color': '#FF334B',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://youtube.com/tv || firefox https://youtube.com',
    },
    'browser': {
      'name': 'Browser',
      'icon': 'browser',
      'color': '#38BDF8',
      'type': 'apt',
      'package': 'chromium',
      'command': 'chromium --kiosk https://google.com || firefox https://google.com',
    },
    'media': {
      'name': 'Media',
      'icon': 'media',
      'color': '#B388FF',
      'type': 'apt',
      'package': 'vlc',
      'category': 'AudioVideo',
      'command': '',
    },
    'files': {
      'name': 'Files',
      'icon': 'files',
      'color': '#38EF7D',
      'type': 'apt',
      'package': 'thunar',
      'command': 'thunar || nemo || nautilus || pcmanfm || dolphin || xdg-open "\$HOME"',
    },
    'facebook': {
      'name': 'Facebook',
      'icon': 'facebook',
      'color': '#1877F2',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://www.facebook.com || firefox https://www.facebook.com',
    },
    'instagram': {
      'name': 'Instagram',
      'icon': 'instagram',
      'color': '#E1306C',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://www.instagram.com || firefox https://www.instagram.com',
    },
    'whatsapp': {
      'name': 'WhatsApp',
      'icon': 'whatsapp',
      'color': '#25D366',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://web.whatsapp.com || firefox https://web.whatsapp.com',
    },
    'telegram': {
      'name': 'Telegram',
      'icon': 'telegram',
      'color': '#229ED9',
      'type': 'apt',
      'package': 'telegram-desktop',
      'command': 'telegram-desktop',
    },
    'quran': {
      'name': 'Quran',
      'icon': 'quran',
      'color': '#10B981',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://quran.com || firefox https://quran.com',
    },
    'maps': {
      'name': 'Maps',
      'icon': 'maps',
      'color': '#34D399',
      'type': 'webapp',
      'package': 'chromium',
      'command': 'chromium --kiosk https://www.openstreetmap.org || firefox https://www.openstreetmap.org',
    },
    'settings': {
      'name': 'Settings',
      'icon': 'settings',
      'color': '#FFD166',
      'type': 'builtin',
      'package': '',
      'command': '__OPEN_SETTINGS__',
    },
    'apps': {
      'name': 'Apps',
      'icon': 'apps',
      'color': '#00A3FF',
      'type': 'builtin',
      'package': '',
      'command': '__OPEN_APPS__',
    },
    'terminal': {
      'name': 'Terminal',
      'icon': 'terminal',
      'color': '#00F5D4',
      'type': 'apt',
      'package': 'xfce4-terminal',
      'command': 'xfce4-terminal || x-terminal-emulator || gnome-terminal || alacritty || xterm',
    },
  };

  static Map<String, String>? resolveRegistryRef(String rawRef) {
    final key = rawRef.trim().toLowerCase();
    if (key.isEmpty) return null;
    return builtInRegistry[key];
  }

  static String? sanitizePackageName(String raw) {
    final clean = raw.trim().toLowerCase();
    if (RegExp(r'^[a-z0-9][a-z0-9+.-]{1,63}$').hasMatch(clean)) {
      return clean;
    }
    return null;
  }
  static const Set<String> protectedCorePackages = {
    'systemd',
    'systemd-sysv',
    'xorg',
    'xserver-xorg',
    'openbox',
    'lightdm',
    'libmpv2',
    'libmpv-dev',
    'libgtk-3-0',
    'pipewire',
    'pipewire-audio',
    'pipewire-pulse',
    'network-manager',
    'bash',
    'dpkg',
    'apt',
    'sudo',
    'base-files',
    'linux-image-amd64',
  };

  static File get _cfgFile => File(resolveCastidoPath('apps_config.json'));

  static CastidoAppsConfig loadConfigSync() {
    try {
      if (_cfgFile.existsSync()) {
        final raw = jsonDecode(_cfgFile.readAsStringSync());
        if (raw is Map) {
          final hidden = (raw['hiddenFromHome'] is List)
              ? (raw['hiddenFromHome'] as List).map((e) => e.toString()).toList()
              : <String>[];
          final pinned = (raw['pinnedApps'] is List)
              ? (raw['pinnedApps'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
              : <Map<String, dynamic>>[];
          return CastidoAppsConfig(hiddenFromHome: hidden, pinnedApps: pinned);
        }
      }
    } catch (_) {}
    return CastidoAppsConfig(hiddenFromHome: [], pinnedApps: []);
  }

  static Future<void> saveConfig(CastidoAppsConfig cfg) async {
    try {
      await _cfgFile.writeAsString(jsonEncode({
        'hiddenFromHome': cfg.hiddenFromHome,
        'pinnedApps': cfg.pinnedApps,
      }));
    } catch (_) {}
  }

  static final Map<String, String?> _iconCache = {};
  static List<CastidoInstalledApp>? _cachedApps;

  static void invalidateCache() {
    _cachedApps = null;
  }

  static List<CastidoInstalledApp>? get cachedApps => _cachedApps;

  static String? _resolveIconWithCache(String? iconVal, Map<String, String?> cache) {
    if (iconVal == null || iconVal.trim().isEmpty) return null;
    final clean = iconVal.trim();
    if (cache.containsKey(clean)) return cache[clean];

    if (clean.startsWith('/')) {
      final res = File(clean).existsSync() ? clean : null;
      cache[clean] = res;
      return res;
    }

    final nameOnly = clean.endsWith('.png') ? clean.substring(0, clean.length - 4) : clean;
    final candidates = [
      '/usr/share/icons/hicolor/128x128/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/96x96/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/64x64/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/48x48/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/256x256/apps/$nameOnly.png',
      '/usr/share/pixmaps/$nameOnly.png',
      '/usr/share/pixmaps/$clean',
      '/usr/share/icons/hicolor/32x32/apps/$nameOnly.png',
    ];

    for (final p in candidates) {
      if (File(p).existsSync()) {
        cache[clean] = p;
        return p;
      }
    }

    for (final theme in ['Adwaita', 'Yaru', 'Mint-Y', 'Papirus', 'breeze', 'gnome']) {
      for (final size in ['64x64', '48x48', '128x128', '32x32', 'apps']) {
        final p = '/usr/share/icons/$theme/$size/apps/$nameOnly.png';
        if (File(p).existsSync()) {
          cache[clean] = p;
          return p;
        }
        final p2 = '/usr/share/icons/$theme/$size/$nameOnly.png';
        if (File(p2).existsSync()) {
          cache[clean] = p2;
          return p2;
        }
      }
      for (final sub in ['apps', 'places', 'categories']) {
        for (final sz in ['64', '48', '96', '128', '32']) {
          final p3 = '/usr/share/icons/$theme/$sub/$sz/$nameOnly.png';
          if (File(p3).existsSync()) {
            cache[clean] = p3;
            return p3;
          }
        }
      }
    }
    cache[clean] = null;
    return null;
  }

  static String? resolveIcon(String? iconVal) => _resolveIconWithCache(iconVal, _iconCache);

  static Future<List<CastidoInstalledApp>> scanDesktopAppsAsync({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedApps != null) return _cachedApps!;
    final home = Platform.environment['HOME'] ?? '';
    final list = await Isolate.run(() => _scanDesktopAppsWorker(home));
    _cachedApps = list;
    return list;
  }

  static List<CastidoInstalledApp> scanDesktopApps() {
    final home = Platform.environment['HOME'] ?? '';
    final list = _scanDesktopAppsWorker(home);
    _cachedApps = list;
    return list;
  }

  static List<CastidoInstalledApp> _scanDesktopAppsWorker(String home) {
    final List<CastidoInstalledApp> apps = [];
    final Set<String> seenNames = {};
    final Map<String, String?> localIconCache = {};
    final dirs = [
      if (home.isNotEmpty) Directory('$home/.local/share/applications'),
      Directory('/usr/share/applications'),
    ];

    for (final dir in dirs) {
      if (!dir.existsSync()) continue;
      try {
        for (final ent in dir.listSync()) {
          if (ent is! File || !ent.path.endsWith('.desktop')) continue;
          try {
            final lines = ent.readAsLinesSync();
            String name = '';
            String exec = '';
            String cats = '';
            String iconStr = '';
            bool noDisplay = false;
            bool inMain = false;

            for (final raw in lines) {
              final line = raw.trim();
              if (line.startsWith('[')) {
                inMain = (line == '[Desktop Entry]');
                continue;
              }
              if (!inMain || line.isEmpty || line.startsWith('#')) continue;
              if (line.startsWith('NoDisplay=true') || line.startsWith('Hidden=true')) {
                noDisplay = true;
              } else if (line.startsWith('Name=') && name.isEmpty) {
                name = line.substring(5).trim();
              } else if (line.startsWith('Exec=') && exec.isEmpty) {
                exec = line.substring(5).trim();
              } else if (line.startsWith('Categories=') && cats.isEmpty) {
                cats = line.substring(11).trim();
              } else if (line.startsWith('Icon=') && iconStr.isEmpty) {
                iconStr = line.substring(5).trim();
              }
            }

            if (noDisplay || name.isEmpty || exec.isEmpty) continue;
            final cleanExec = exec.replaceAll(RegExp(r'%[uUfFickdnvm]'), '').trim();
            if (cleanExec.isEmpty || seenNames.contains(name)) continue;
            seenNames.add(name);
            apps.add(CastidoInstalledApp(
              name: name,
              execCmd: cleanExec,
              desktopPath: ent.path,
              categories: cats,
              iconName: iconStr,
              resolvedIconPath: _resolveIconWithCache(iconStr, localIconCache),
            ));
          } catch (_) {}
        }
      } catch (_) {}
    }

    apps.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return apps;
  }

  static Future<String?> findOwningPackage(String desktopPath) async {
    try {
      final res = await Process.run('dpkg', ['-S', desktopPath]);
      if (res.exitCode == 0) {
        final out = res.stdout.toString().trim();
        if (out.contains(':')) {
          return out.split(':').first.trim();
        }
      }
    } catch (_) {}
    return null;
  }
}

class CastidoAppsTab extends StatefulWidget {
  final Color accentColor;
  final void Function(String cmd) onRunSystemTool;
  final VoidCallback onAppsChanged;
  final List<String> homeAppNames;
  final bool isGuestSession;
  final List<String> guestAllowedApps;
  final CastidoGuestManager? guestManager;
  final VoidCallback? onGuestChanged;

  const CastidoAppsTab({
    super.key,
    required this.accentColor,
    required this.onRunSystemTool,
    required this.onAppsChanged,
    this.homeAppNames = const [],
    this.isGuestSession = false,
    this.guestAllowedApps = const ['YouTube', 'Browser', 'Media', 'Files', 'Facebook', 'Instagram'],
    this.guestManager,
    this.onGuestChanged,
  });

  @override
  State<CastidoAppsTab> createState() => _CastidoAppsTabState();
}

class _CastidoAppsTabState extends State<CastidoAppsTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _aptCtrl = TextEditingController();
  List<CastidoInstalledApp> _allApps = [];
  late CastidoAppsConfig _cfg;
  String _query = '';
  bool _busy = false;
  String _activeSubTab = 'installed'; // 'installed' or 'store'
  List<CastidoToolItem> _storeTools = [];
  late CastidoToolsConfig _toolsCfg;
  String? _busyToolId;
  String? _pendingBannerPkg;
  String? _pendingBannerName;
  String? _pendingBannerIcon;
  String? _pendingBannerMsg;

  void _consumePendingPrefill() {
    if (widget.isGuestSession) {
      CastidoAppsManager.clearPendingPrefill();
      _pendingBannerPkg = null;
      _pendingBannerName = null;
      _pendingBannerIcon = null;
      _pendingBannerMsg = null;
      return;
    }
    final pkg = CastidoAppsManager.pendingAptPrefill;
    if (pkg != null && pkg.trim().isNotEmpty) {
      _aptCtrl.text = pkg.trim();
      _pendingBannerPkg = pkg.trim();
      _pendingBannerName = (CastidoAppsManager.pendingAptAppName ?? pkg).trim();
      _pendingBannerIcon = CastidoAppsManager.pendingAptIconPath;
      _pendingBannerMsg = CastidoAppsManager.pendingAptMessage;
      _activeSubTab = 'installed';
      CastidoAppsManager.clearPendingPrefill();
    }
  }

  @override
  void initState() {
    super.initState();
    _consumePendingPrefill();
    _reload();
  }

  @override
  void didUpdateWidget(covariant CastidoAppsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (CastidoAppsManager.pendingAptPrefill != null || widget.isGuestSession) {
      _consumePendingPrefill();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _aptCtrl.dispose();
    super.dispose();
  }

  void _reload({bool forceRefresh = false}) {
    final cached = CastidoAppsManager.cachedApps;
    setState(() {
      _cfg = CastidoAppsManager.loadConfigSync();
      if (cached != null) _allApps = cached;
      _toolsCfg = CastidoToolsManager.loadConfigSync();
    });
    if (forceRefresh || cached == null) {
      CastidoAppsManager.scanDesktopAppsAsync(forceRefresh: forceRefresh).then((apps) {
        if (mounted) setState(() => _allApps = apps);
      });
    }
    CastidoToolsManager.fetchCatalog().then((items) {
      if (mounted) setState(() => _storeTools = items);
    });
  }

  Future<void> _togglePin(CastidoInstalledApp app) async {
    final exists = _cfg.pinnedApps.any((p) => p['name'] == app.name);
    if (exists) {
      _cfg.pinnedApps.removeWhere((p) => p['name'] == app.name);
    } else {
      _cfg.hiddenFromHome.remove(app.name);
      _cfg.pinnedApps.add({
        'name': app.name,
        'icon': app.iconName ?? 'apps',
        'iconPath': app.resolvedIconPath ?? '',
        'command': app.execCmd,
      });
    }
    await CastidoAppsManager.saveConfig(_cfg);
    setState(() {});
    widget.onAppsChanged();
  }

  Future<void> _toggleHide(CastidoInstalledApp app) async {
    if (_cfg.hiddenFromHome.contains(app.name)) {
      _cfg.hiddenFromHome.remove(app.name);
    } else {
      _cfg.pinnedApps.removeWhere((p) => p['name'] == app.name);
      _cfg.hiddenFromHome.add(app.name);
    }
    await CastidoAppsManager.saveConfig(_cfg);
    setState(() {});
    widget.onAppsChanged();
  }

  Future<void> _removeFromHomeByName(String appName) async {
    final bool wasPinned = _cfg.pinnedApps.any((p) => (p['name'] ?? '').toString() == appName);
    if (wasPinned) {
      _cfg.pinnedApps.removeWhere((p) => (p['name'] ?? '').toString() == appName);
    } else if (!_cfg.hiddenFromHome.contains(appName)) {
      _cfg.hiddenFromHome.add(appName);
    }
    await CastidoAppsManager.saveConfig(_cfg);
    setState(() {});
    widget.onAppsChanged();
    _toast('Removed "$appName" from Home Screen');
  }

  Future<void> _restoreHiddenByName(String appName) async {
    _cfg.hiddenFromHome.remove(appName);
    await CastidoAppsManager.saveConfig(_cfg);
    setState(() {});
    widget.onAppsChanged();
    _toast('Restored "$appName" to Home Screen');
  }

  Widget _buildHomeAppsCard() {
    final homeNames = widget.homeAppNames;
    final hiddenNames = _cfg.hiddenFromHome;
    if (homeNames.isEmpty && hiddenNames.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF131D33),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.accentColor.withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.home_rounded, size: 15, color: widget.accentColor),
              const SizedBox(width: 6),
              Text(
                widget.isGuestSession
                    ? 'ON HOME SCREEN (${homeNames.length})'
                    : 'ON HOME SCREEN (${homeNames.length}) — CLICK × TO REMOVE',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white70,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: homeNames.map((n) {
              final bool isPinned = _cfg.pinnedApps.any((p) => (p['name'] ?? '').toString() == n);
              return Container(
                padding: const EdgeInsets.only(left: 10, right: 4, top: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF090F1D),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isPinned ? widget.accentColor.withOpacity(0.45) : Colors.white12,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      n,
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                    if (!widget.isGuestSession) ...[
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _removeFromHomeByName(n),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.close_rounded, size: 14, color: Colors.redAccent),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
          if (!widget.isGuestSession && hiddenNames.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'HIDDEN THEME APPS — CLICK + TO RESTORE',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white38, letterSpacing: 1.0),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: hiddenNames.map((n) {
                return InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _restoreHiddenByName(n),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(n, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                        const SizedBox(width: 4),
                        const Icon(Icons.add_rounded, size: 14, color: Color(0xFF38EF7D)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _installApk() async {
    try {
      final whichWaydroid = await Process.run('which', ['waydroid']);
      if (whichWaydroid.exitCode != 0 || whichWaydroid.stdout.toString().trim().isEmpty) {
        _toast('Waydroid is not installed. Please install it from Official Tools Store first!');
        return;
      }
      final result = await Process.run('zenity', [
        '--file-selection',
        '--title=Select Android Package (*.apk)',
        '--file-filter=Android Package (*.apk) | *.apk *.APK',
      ]);
      if (result.exitCode != 0) return;
      final srcPath = result.stdout.toString().trim();
      if (srcPath.isEmpty || !File(srcPath).existsSync()) return;

      setState(() => _busy = true);
      _toast('Installing Android APK...');
      final res = await Process.run('pkexec', ['waydroid', 'app', 'install', srcPath]);
      if (mounted) {
        setState(() => _busy = false);
        CastidoAppsManager.invalidateCache();
        _reload(forceRefresh: true);
        widget.onAppsChanged();
        _toast(res.exitCode == 0 ? 'Installed Android App (.apk)!' : 'APK install failed/cancelled');
      }
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('APK error: $e');
    }
  }

  Future<void> _installAppImage() async {
    try {
      final result = await Process.run('zenity', [
        '--file-selection',
        '--title=Select Linux AppImage (*.AppImage)',
        '--file-filter=AppImage (*.AppImage *.appimage) | *.AppImage *.appimage',
      ]);
      if (result.exitCode != 0) return;
      final srcPath = result.stdout.toString().trim();
      if (srcPath.isEmpty || !File(srcPath).existsSync()) return;

      setState(() => _busy = true);
      final fileName = srcPath.split(Platform.pathSeparator).last;
      final appName = fileName.replaceAll(RegExp(r'\.appimage$', caseSensitive: false), '').replaceAll(RegExp(r'[-_]'), ' ');

      final home = Platform.environment['HOME'] ?? '/home/castido';
      final appDir = Directory('$home/Applications');
      if (!await appDir.exists()) await appDir.create(recursive: true);

      final destPath = '${appDir.path}${Platform.pathSeparator}$fileName';
      if (srcPath != destPath) {
        await File(srcPath).copy(destPath);
      }
      await Process.run('chmod', ['+x', destPath]);

      final desktopDir = Directory('$home/.local/share/applications');
      if (!await desktopDir.exists()) await desktopDir.create(recursive: true);

      final desktopContent = '''[Desktop Entry]
Type=Application
Name=$appName
Exec="$destPath"
Icon=application-x-executable
Terminal=false
Categories=Utility;
''';
      final desktopFile = File('${desktopDir.path}${Platform.pathSeparator}appimage_${DateTime.now().millisecondsSinceEpoch}.desktop');
      await desktopFile.writeAsString(desktopContent);

      _cfg.pinnedApps.add({
        'name': appName,
        'icon': 'apps',
        'command': '"$destPath"',
      });
      await CastidoAppsManager.saveConfig(_cfg);

      if (mounted) {
        setState(() => _busy = false);
        CastidoAppsManager.invalidateCache();
        _reload(forceRefresh: true);
        widget.onAppsChanged();
        _toast('Installed & Pinned $appName (.AppImage)!');
      }
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('AppImage error: $e');
    }
  }

  Future<void> _installDeb() async {
    try {
      final result = await Process.run('zenity', [
        '--file-selection',
        '--title=Select Debian Package (.deb)',
        '--file-filter=Debian Package (*.deb) | *.deb',
      ]);
      if (result.exitCode != 0) return;
      final path = result.stdout.toString().trim();
      if (path.isEmpty) return;

      setState(() => _busy = true);
      final res = await Process.run('pkexec', ['apt-get', 'install', '-y', path]);
      if (mounted) {
        setState(() => _busy = false);
        CastidoAppsManager.invalidateCache();
        _reload(forceRefresh: true);
        _toast(res.exitCode == 0 ? 'Installed .deb successfully!' : 'Install failed/cancelled.');
      }
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('Install error: $e');
    }
  }

  Future<void> _installApt() async {
    if (widget.isGuestSession) {
      _toast('Permission denied: Guest cannot install packages');
      return;
    }
    final pkg = _aptCtrl.text.trim();
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.+\-]+$').hasMatch(pkg)) {
      _toast('Enter a valid package name (e.g. vlc, htop)');
      return;
    }
    setState(() => _busy = true);
    CastidoLogger.info('Installing package via apt: $pkg');
    final res = await Process.run('pkexec', [
      'sh',
      '-c',
      'apt-get install -y "\$1" || (apt-get update && apt-get install -y "\$1")',
      '_',
      pkg,
    ]);
    if (mounted) {
      setState(() {
        _busy = false;
        if (res.exitCode == 0) {
          _aptCtrl.clear();
          if (_pendingBannerPkg == pkg) {
            _pendingBannerPkg = null;
            _pendingBannerName = null;
            _pendingBannerIcon = null;
            _pendingBannerMsg = null;
          }
        }
      });
      CastidoAppsManager.invalidateCache();
      _reload(forceRefresh: true);
      if (res.exitCode == 0) widget.onAppsChanged();
      _toast(res.exitCode == 0 ? 'Installed $pkg!' : 'Failed to install $pkg');
    }
  }

  Future<void> _uninstallApp(CastidoInstalledApp app) async {
    final pkg = await CastidoAppsManager.findOwningPackage(app.desktopPath);
    if (pkg == null || pkg.isEmpty) {
      _toast('Cannot determine apt package for ${app.name}');
      return;
    }
    if (CastidoAppsManager.protectedCorePackages.contains(pkg.toLowerCase())) {
      _toast('Blocked: "$pkg" is a protected Core OS package!');
      return;
    }
    if (!mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1120),
        title: Text('Uninstall ${app.name}?', style: const TextStyle(color: Colors.white)),
        content: Text('This will remove Debian package "$pkg".', style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _busy = true);
    final res = await Process.run('pkexec', ['apt-get', 'remove', '-y', pkg]);
    if (mounted) {
      setState(() => _busy = false);
      CastidoAppsManager.invalidateCache();
      _reload(forceRefresh: true);
      _toast(res.exitCode == 0 ? 'Uninstalled $pkg' : 'Uninstall failed/cancelled');
    }
  }

  void _toast(String msg) {
    CastidoLogger.info(msg);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        backgroundColor: const Color(0xFF0F172A),
        content: Text(msg, style: TextStyle(color: widget.accentColor)),
      ));
  }

  Widget _utilChip(IconData icon, String label, VoidCallback onTap) {
    return ActionChip(
      backgroundColor: const Color(0xFF131D33),
      side: BorderSide(color: widget.accentColor.withOpacity(0.35)),
      avatar: Icon(icon, size: 15, color: widget.accentColor),
      label: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold)),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _allApps
        .where((a) => _query.isEmpty || a.name.toLowerCase().contains(_query))
        .where((a) {
          if (!widget.isGuestSession) return true;
          return widget.guestAllowedApps.any((g) => g.toLowerCase() == a.name.toLowerCase());
        })
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.isGuestSession)
          Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFF090F1D),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _activeSubTab = 'installed'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _activeSubTab == 'installed' ? widget.accentColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '📦 Installed Desktop Apps (${_allApps.length})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _activeSubTab == 'installed' ? Colors.black : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _activeSubTab = 'store'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _activeSubTab == 'store' ? widget.accentColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.verified_rounded, size: 14, color: _activeSubTab == 'store' ? Colors.black : widget.accentColor),
                        const SizedBox(width: 6),
                        Text(
                          '🛡 Official Tools Store',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _activeSubTab == 'store' ? Colors.black : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!widget.isGuestSession && _activeSubTab == 'store') _buildToolsStoreView(),
        if (widget.isGuestSession || _activeSubTab == 'installed') ...[
          _buildHomeAppsCard(),
          if (widget.isGuestSession)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.amber.withOpacity(0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.amber.withOpacity(0.45)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline_rounded, color: Colors.amber, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Guest Mode: System Utilities, Terminal & Package Installers are Admin-Locked. You can still browse and launch Guest-safe apps below.',
                      style: TextStyle(color: Colors.amber, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const Text(
              'OS UTILITIES & PACKAGE INSTALLER',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _utilChip(Icons.terminal_rounded, 'Terminal', () => widget.onRunSystemTool('x-terminal-emulator || xfce4-terminal || gnome-terminal')),
                _utilChip(Icons.folder_open_rounded, 'File Manager', () => widget.onRunSystemTool('xdg-open "${getCastidoBaseDir()}"')),
                _utilChip(Icons.wifi_rounded, 'Network / Wi-Fi', () => widget.onRunSystemTool('nm-connection-editor || x-terminal-emulator -e nmtui')),
                _utilChip(Icons.edit_note_rounded, 'Edit theme.json', () => widget.onRunSystemTool('xdg-open "${resolveCastidoPath("theme.json")}"')),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  onPressed: _busy ? null : _installDeb,
                  icon: const Icon(Icons.install_desktop_rounded, size: 16),
                  label: const Text('+ Install .deb', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E293B), foregroundColor: widget.accentColor, side: BorderSide(color: widget.accentColor.withOpacity(0.6)), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  onPressed: _busy ? null : _installAppImage,
                  icon: const Icon(Icons.terminal_rounded, size: 16),
                  label: const Text('+ Install .AppImage', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E293B), foregroundColor: const Color(0xFF3DDC84), side: BorderSide(color: const Color(0xFF3DDC84).withOpacity(0.6)), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  onPressed: _busy ? null : _installApk,
                  icon: const Icon(Icons.android_rounded, size: 16),
                  label: const Text('+ Install .apk', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],

        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: widget.accentColor),
                  hintText: 'Search ${ _allApps.length } installed apps...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF131D33),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ),
            if (!widget.isGuestSession) ...[
              const SizedBox(width: 10),
              SizedBox(
                width: 210,
                child: TextField(
                  controller: _aptCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'apt package (e.g. vlc)',
                    hintStyle: const TextStyle(color: Colors.white38),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF131D33),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E293B), foregroundColor: widget.accentColor, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
                onPressed: _busy ? null : _installApt,
                child: Text(_busy ? 'Working...' : 'Install apt', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),

        if (!widget.isGuestSession && _pendingBannerPkg != null) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0F1A2E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: widget.accentColor.withOpacity(0.55), width: 1.4),
            ),
            child: Row(
              children: [
                if (_pendingBannerIcon != null &&
                    _pendingBannerIcon!.isNotEmpty &&
                    File(_pendingBannerIcon!).existsSync())
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(File(_pendingBannerIcon!), width: 42, height: 42, fit: BoxFit.contain),
                  )
                else
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: widget.accentColor.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.downloading_rounded, color: widget.accentColor, size: 24),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Install ${_pendingBannerName ?? _pendingBannerPkg} (${_pendingBannerPkg!})',
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _pendingBannerMsg ?? 'Package is ready for 1-click installation.',
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _pendingBannerPkg = null),
                  child: const Text('Dismiss', style: TextStyle(color: Colors.white54, fontSize: 11.5)),
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accentColor,
                    foregroundColor: const Color(0xFF04101F),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  ),
                  onPressed: _busy
                      ? null
                      : () {
                          _aptCtrl.text = _pendingBannerPkg!;
                          _installApt();
                        },
                  icon: Icon(_busy ? Icons.hourglass_top_rounded : Icons.download_rounded, size: 16),
                  label: Text(_busy ? 'Installing...' : 'Install Now', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
          ),
        ],

        if (_cfg.hiddenFromHome.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _cfg.hiddenFromHome.map((h) {
              return Chip(
                backgroundColor: const Color(0xFF1E293B),
                label: Text('Hidden: $h', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                deleteIcon: const Icon(Icons.visibility_rounded, size: 14, color: Colors.white70),
                onDeleted: () async {
                  _cfg.hiddenFromHome.remove(h);
                  await CastidoAppsManager.saveConfig(_cfg);
                  setState(() {});
                  widget.onAppsChanged();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
        ],

        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 10,
            childAspectRatio: 3.1,
          ),
          itemCount: filtered.length,
          itemBuilder: (context, idx) {
            final app = filtered[idx];
            final isPinned = _cfg.pinnedApps.any((p) => p['name'] == app.name);
            final isHidden = _cfg.hiddenFromHome.contains(app.name);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF131D33),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isPinned ? widget.accentColor.withOpacity(0.6) : Colors.white10),
              ),
              child: Row(
                children: [
                  if (app.resolvedIconPath != null && File(app.resolvedIconPath!).existsSync())
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(app.resolvedIconPath!),
                        width: 32,
                        height: 32,
                        cacheWidth: 96,
                        cacheHeight: 96,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => CircleAvatar(
                          radius: 16,
                          backgroundColor: widget.accentColor.withOpacity(0.16),
                          child: Icon(Icons.apps_rounded, size: 18, color: widget.accentColor),
                        ),
                      ),
                    )
                  else
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: widget.accentColor.withOpacity(0.16),
                      child: Icon(Icons.apps_rounded, size: 18, color: widget.accentColor),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(app.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                        Text(app.execCmd, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 10, fontFamily: 'monospace')),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Launch App',
                    onPressed: () {
                      if (!CastidoSecurityGuard.isShellCommandSafe(app.execCmd)) {
                        _toast('Security Alert: Blocked unsafe launch command in .desktop file!');
                        return;
                      }
                      if (widget.isGuestSession && !CastidoIsolationManager.isCommandAllowedForGuest(app.execCmd)) {
                        _toast('Restricted App in Guest Mode!');
                        return;
                      }
                      widget.onRunSystemTool(app.execCmd);
                    },
                    icon: Icon(Icons.play_arrow_rounded, color: widget.accentColor, size: 20),
                  ),
                  if (!widget.isGuestSession) ...[
                    if (widget.guestManager != null)
                      Builder(builder: (ctx) {
                        final bool isGuestAllowed = widget.guestManager!.isAppAllowed(app.name);
                        return IconButton(
                          tooltip: isGuestAllowed ? 'Permitted for Guest (Click to revoke)' : 'Disallowed for Guest (Click to permit)',
                          onPressed: () async {
                            final list = List<String>.from(widget.guestManager!.config.allowedApps);
                            if (isGuestAllowed) {
                              list.removeWhere((a) => a.toLowerCase() == app.name.toLowerCase());
                            } else {
                              list.add(app.name);
                            }
                            await widget.guestManager!.updatePermissions(allowedApps: list);
                            setState(() {});
                            widget.onGuestChanged?.call();
                          },
                          icon: Icon(
                            isGuestAllowed ? Icons.shield_rounded : Icons.shield_outlined,
                            color: isGuestAllowed ? const Color(0xFF38EF7D) : Colors.white24,
                            size: 19,
                          ),
                        );
                      }),
                    IconButton(
                      tooltip: isPinned ? 'Pinned to Home (Click to Unpin)' : 'Pin to Home',
                      onPressed: () => _togglePin(app),
                      icon: Icon(
                        isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                        color: isPinned ? const Color(0xFF38EF7D) : Colors.white24,
                        size: 19,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Uninstall',
                      onPressed: _busy ? null : () => _uninstallApp(app),
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        ],
      ],
    );
  }

  Widget _buildToolsStoreView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: widget.accentColor.withOpacity(0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.security_rounded, color: widget.accentColor, size: 24),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'AS-INVENTIONS Verified Tools Catalog • Ed25519 Cryptographic Signature & SHA-256 Integrity Enforced',
                  style: TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_storeTools.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          if (_allApps.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 10,
              childAspectRatio: 2.2,
            ),
            itemCount: _storeTools.length,
            itemBuilder: (context, idx) {
              final tool = _storeTools[idx];
              final isInstalled = CastidoToolsManager.isToolInstalled(tool);
              final isEnabled = _toolsCfg.enabledToolIds.contains(tool.id);
              final isWorking = _busyToolId == tool.id;

              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isInstalled ? tool.accentColor.withOpacity(0.6) : Colors.white10),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: tool.accentColor.withOpacity(0.18),
                      child: Icon(_getToolIcon(tool.icon), color: tool.accentColor, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(tool.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(4)),
                                child: Text(tool.category, style: TextStyle(color: tool.accentColor, fontSize: 9, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(tool.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white38, fontSize: 10.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isWorking)
                      const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    else if (tool.type == 'kiosk_extension') ...[
                      if (!isInstalled)
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                          onPressed: () async {
                            setState(() => _busyToolId = tool.id);
                            final err = await CastidoToolsManager.installCustomToolBundle(tool);
                            if (mounted) {
                              setState(() => _busyToolId = null);
                              _reload();
                              _toast(err == null ? 'Installed ${{tool.name}}!' : err);
                            }
                          },
                          child: const Text('Install', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        )
                      else ...[
                        IconButton(
                          tooltip: isEnabled ? 'Disable' : 'Enable',
                          icon: Icon(isEnabled ? Icons.check_circle_rounded : Icons.pause_circle_outline_rounded, color: isEnabled ? const Color(0xFF38EF7D) : Colors.white38),
                          onPressed: () async {
                            if (isEnabled) {
                              _toolsCfg.enabledToolIds.remove(tool.id);
                            } else {
                              _toolsCfg.enabledToolIds.add(tool.id);
                            }
                            await CastidoToolsManager.saveConfig(_toolsCfg);
                            setState(() {});
                            _toast(isEnabled ? 'Disabled ${{tool.name}}' : 'Enabled ${{tool.name}}');
                          },
                        ),
                        IconButton(
                          tooltip: 'Uninstall',
                          icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                          onPressed: () async {
                            await CastidoToolsManager.uninstallTool(tool);
                            _reload();
                            _toast('Uninstalled ${{tool.name}}');
                          },
                        ),
                      ],
                    ] else if (tool.type == 'apt') ...[
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isInstalled ? const Color(0xFF1E293B) : widget.accentColor,
                          foregroundColor: isInstalled ? widget.accentColor : Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () async {
                          if (isInstalled) {
                            widget.onRunSystemTool(tool.package.split(' ').first);
                            _toast('Launching ${{tool.name}}...');
                          } else {
                            setState(() => _busyToolId = tool.id);
                            final res = await Process.run('pkexec', ['apt-get', 'install', '-y', ...tool.package.split(' ')]);
                            if (mounted) {
                              setState(() => _busyToolId = null);
                              _reload();
                              _toast(res.exitCode == 0 ? 'Installed ${{tool.name}}!' : 'Install failed/cancelled');
                            }
                          }
                        },
                        child: Text(isInstalled ? 'Launch' : 'Install', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  IconData _getToolIcon(String ic) {
    switch (ic) {
      case 'shield': return Icons.shield_rounded;
      case 'swipe_up': return Icons.swipe_up_rounded;
      case 'android': return Icons.android_rounded;
      case 'web': return Icons.language_rounded;
      case 'movie': return Icons.movie_filter_rounded;
      case 'tv': return Icons.tv_rounded;
      default: return Icons.extension_rounded;
    }
  }
}
