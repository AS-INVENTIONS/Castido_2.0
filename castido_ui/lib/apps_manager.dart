import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

import 'app_paths.dart';
import 'castido_logger.dart';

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

  static String? resolveIcon(String? iconVal) {
    if (iconVal == null || iconVal.trim().isEmpty) return null;
    final clean = iconVal.trim();
    if (clean.startsWith('/') && File(clean).existsSync()) return clean;

    final nameOnly = clean.endsWith('.png') ? clean.substring(0, clean.length - 4) : clean;

    final candidates = [
      '/usr/share/pixmaps/$nameOnly.png',
      '/usr/share/pixmaps/$nameOnly.xpm',
      '/usr/share/pixmaps/$clean',
      '/usr/share/icons/hicolor/48x48/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/64x64/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/128x128/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/256x256/apps/$nameOnly.png',
      '/usr/share/icons/hicolor/32x32/apps/$nameOnly.png',
    ];

    for (final p in candidates) {
      if (File(p).existsSync()) return p;
    }

    for (final theme in ['Mint-Y', 'Yaru', 'Adwaita', 'gnome', 'breeze', 'Papirus']) {
      for (final size in ['48x48', '64x64', '32x32', 'apps']) {
        final p = '/usr/share/icons/$theme/$size/apps/$nameOnly.png';
        if (File(p).existsSync()) return p;
        final p2 = '/usr/share/icons/$theme/$size/$nameOnly.png';
        if (File(p2).existsSync()) return p2;
      }
    }
    return null;
  }

  static List<CastidoInstalledApp> scanDesktopApps() {
    final List<CastidoInstalledApp> apps = [];
    final Set<String> seenNames = {};
    final home = Platform.environment['HOME'] ?? '';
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
              resolvedIconPath: resolveIcon(iconStr),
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

  const CastidoAppsTab({
    super.key,
    required this.accentColor,
    required this.onRunSystemTool,
    required this.onAppsChanged,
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

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _aptCtrl.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _cfg = CastidoAppsManager.loadConfigSync();
      _allApps = CastidoAppsManager.scanDesktopApps();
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
        'icon': 'apps',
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
        _reload();
        _toast(res.exitCode == 0 ? 'Installed .deb successfully!' : 'Install failed/cancelled.');
      }
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _toast('Install error: $e');
    }
  }

  Future<void> _installApt() async {
    final pkg = _aptCtrl.text.trim();
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.+\-]+$').hasMatch(pkg)) {
      _toast('Enter a valid package name (e.g. vlc, htop)');
      return;
    }
    setState(() => _busy = true);
    CastidoLogger.info('Installing package via apt: $pkg');
    final res = await Process.run('pkexec', ['apt-get', 'install', '-y', pkg]);
    if (mounted) {
      setState(() => _busy = false);
      if (res.exitCode == 0) _aptCtrl.clear();
      _reload();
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
      _reload();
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
    final filtered = _allApps.where((a) => _query.isEmpty || a.name.toLowerCase().contains(_query)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          ],
        ),
        const SizedBox(height: 14),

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
        ),
        const SizedBox(height: 12),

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
                    onPressed: () => widget.onRunSystemTool(app.execCmd),
                    icon: Icon(Icons.play_arrow_rounded, color: widget.accentColor, size: 20),
                  ),
                  IconButton(
                    tooltip: isPinned ? 'Unpin from Home' : 'Pin to Home',
                    onPressed: () => _togglePin(app),
                    icon: Icon(isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: isPinned ? const Color(0xFF38EF7D) : Colors.white54, size: 18),
                  ),
                  IconButton(
                    tooltip: isHidden ? 'Show on Home' : 'Hide from Home',
                    onPressed: () => _toggleHide(app),
                    icon: Icon(isHidden ? Icons.visibility_off_rounded : Icons.visibility_outlined, color: isHidden ? Colors.amber : Colors.white38, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Uninstall',
                    onPressed: _busy ? null : () => _uninstallApp(app),
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
