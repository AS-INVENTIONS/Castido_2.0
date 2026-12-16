import 'dart:io';
import 'package:flutter/material.dart';
import 'app_paths.dart';

class CastidoDebugConsole extends StatefulWidget {
  final String serverIp;
  final int serverPort;
  final String currentThemeName;
  final String? lastError;
  final Color accentColor;
  final VoidCallback onClose;
  final VoidCallback onReload;
  final Future<void> Function(String presetFile) onSelectPreset;
  final Future<void> Function(String url) onSetWallpaperUrl;
  final Future<void> Function() onClearWallpaper;
  final void Function(String cmd) onRunSystemTool;

  const CastidoDebugConsole({
    super.key,
    required this.serverIp,
    required this.serverPort,
    required this.currentThemeName,
    required this.lastError,
    required this.accentColor,
    required this.onClose,
    required this.onReload,
    required this.onSelectPreset,
    required this.onSetWallpaperUrl,
    required this.onClearWallpaper,
    required this.onRunSystemTool,
  });

  @override
  State<CastidoDebugConsole> createState() => _CastidoDebugConsoleState();
}

class _CastidoDebugConsoleState extends State<CastidoDebugConsole> {
  final TextEditingController _wallpaperCtrl = TextEditingController();
  List<String> _presets = [];

  @override
  void initState() {
    super.initState();
    _scanPresets();
  }

  void _scanPresets() {
    final dir = Directory(resolveCastidoPath('themes'));
    if (dir.existsSync()) {
      setState(() {
        _presets = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .map((f) => f.uri.pathSegments.last)
            .toList()
          ..sort();
      });
    }
  }

  @override
  void dispose() {
    _wallpaperCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withOpacity(0.75),
      child: Center(
        child: Container(
          width: 720,
          constraints: const BoxConstraints(maxHeight: 600),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1120),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: widget.accentColor.withOpacity(0.6), width: 1.8),
            boxShadow: [
              BoxShadow(
                color: widget.accentColor.withOpacity(0.25),
                blurRadius: 40,
                spreadRadius: 5,
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.developer_mode_rounded, color: widget.accentColor, size: 28),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'CASTIDO 2.0 DEVELOPER CONSOLE',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.5,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Active Theme: ${widget.currentThemeName}',
                              style: TextStyle(fontSize: 12, color: widget.accentColor),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 26),

                // Network Developer Port Status
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131D33),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'NETWORK DEV PORT & GUEST WEB REMOTE',
                            style: TextStyle(fontSize: 11, color: Colors.white54, letterSpacing: 1.2),
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            'http://${widget.serverIp}:${widget.serverPort}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: widget.accentColor,
                            ),
                          ),
                        ],
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: widget.accentColor.withOpacity(0.2),
                          foregroundColor: widget.accentColor,
                        ),
                        onPressed: widget.onReload,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Reload JSON'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // JSON Error Monitor
                if (widget.lastError != null && widget.lastError!.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.redAccent),
                    ),
                    child: Text(
                      'JSON Error: ${widget.lastError}',
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),

                // Saved Themes Vault (themes/ folder)
                const Text(
                  'SAVED THEME PRESETS (themes/)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                _presets.isEmpty
                    ? const Text('No presets found in themes/ folder', style: TextStyle(color: Colors.white38, fontSize: 12))
                    : Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: _presets.map((file) {
                          return ActionChip(
                            backgroundColor: const Color(0xFF1E293B),
                            side: BorderSide(color: widget.accentColor.withOpacity(0.4)),
                            avatar: Icon(Icons.palette_rounded, size: 16, color: widget.accentColor),
                            label: Text(file, style: const TextStyle(color: Colors.white)),
                            onPressed: () => widget.onSelectPreset(file),
                          );
                        }).toList(),
                      ),
                const SizedBox(height: 18),

                // Wallpaper Linker (Direct URL -> Offline Cache)
                const Text(
                  'WALLPAPER MANAGER (Link or Clear)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E293B),
                        foregroundColor: widget.accentColor,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                      onPressed: () async {
                        try {
                          final result = await Process.run("zenity", ["--file-selection", "--file-filter=Images (png jpg jpeg) | *.png *.jpg *.jpeg"]);
                          if (result.exitCode == 0) {
                            final path = result.stdout.toString().trim();
                            if (path.isNotEmpty) {
                              _wallpaperCtrl.text = path;
                              widget.onSetWallpaperUrl(path);
                            }
                          }
                        } catch (_) {}
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Browse'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _wallpaperCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Paste image URL (https://...) or local file path',
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: const Color(0xFF131D33),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.accentColor,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                      onPressed: () {
                        if (_wallpaperCtrl.text.trim().isNotEmpty) {
                          widget.onSetWallpaperUrl(_wallpaperCtrl.text.trim());
                        }
                      },
                      child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                      onPressed: widget.onClearWallpaper,
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Hidden System Apps & Tools
                const Text(
                  'HIDDEN SYSTEM TOOLS (Admin Only)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _toolButton(Icons.folder_open_rounded, 'File Manager', () => widget.onRunSystemTool('xdg-open "${getCastidoBaseDir()}"')),
                    _toolButton(Icons.terminal_rounded, 'Terminal', () => widget.onRunSystemTool('x-terminal-emulator || xfce4-terminal || gnome-terminal')),
                    _toolButton(Icons.wifi_rounded, 'Network / Wi-Fi', () => widget.onRunSystemTool('nm-connection-editor || x-terminal-emulator -e nmtui')),
                    _toolButton(Icons.edit_note_rounded, 'Edit theme.json', () => widget.onRunSystemTool('xdg-open "${resolveCastidoPath("theme.json")}"')),
                  ],
                ),
                const SizedBox(height: 14),
                const Center(
                  child: Text(
                    'Tip: Press D key or Triple-Click AS-INVENTIONS Logo anytime to toggle this console',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap) {
    return ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF1E293B),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      onPressed: onTap,
      icon: Icon(icon, size: 18, color: widget.accentColor),
      label: Text(label),
    );
  }
}
