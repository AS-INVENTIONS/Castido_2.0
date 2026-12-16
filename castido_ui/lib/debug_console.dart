import 'dart:io';
import 'package:flutter/material.dart';
import 'app_paths.dart';

class CastidoDebugConsole extends StatefulWidget {
  final String serverIp;
  final int serverPort;
  final String currentThemeName;
  final String? lastError;
  final Color accentColor;
  final String activeWallpaperPath;
  final String wallpaperFit;
  final double wallpaperAlignX;
  final double wallpaperAlignY;
  final double wallpaperZoom;
  final bool showLiveLogs;
  final VoidCallback onClose;
  final VoidCallback onReload;
  final Future<void> Function(String presetFile) onSelectPreset;
  final Future<void> Function(String url) onSetWallpaperUrl;
  final Future<void> Function(String fit, double alignX, double alignY, double zoom) onUpdateWallpaperAdjust;
  final Future<void> Function() onClearWallpaper;
  final VoidCallback onToggleLiveLogs;
  final void Function(String cmd) onRunSystemTool;

  const CastidoDebugConsole({
    super.key,
    required this.serverIp,
    required this.serverPort,
    required this.currentThemeName,
    required this.lastError,
    required this.accentColor,
    required this.activeWallpaperPath,
    required this.wallpaperFit,
    required this.wallpaperAlignX,
    required this.wallpaperAlignY,
    required this.wallpaperZoom,
    required this.showLiveLogs,
    required this.onClose,
    required this.onReload,
    required this.onSelectPreset,
    required this.onSetWallpaperUrl,
    required this.onUpdateWallpaperAdjust,
    required this.onClearWallpaper,
    required this.onToggleLiveLogs,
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
    _wallpaperCtrl.text = widget.activeWallpaperPath;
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

  Future<void> _openWallpaperAdjustDialog() async {
    final imgPath = widget.activeWallpaperPath.isNotEmpty
        ? widget.activeWallpaperPath
        : _wallpaperCtrl.text.trim();
    if (imgPath.isEmpty) return;

    String fitMode = widget.wallpaperFit;
    double ax = widget.wallpaperAlignX;
    double ay = widget.wallpaperAlignY;
    double zoom = widget.wallpaperZoom;

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final BoxFit boxFit = fitMode == 'contain'
                ? BoxFit.contain
                : (fitMode == 'fill' ? BoxFit.fill : BoxFit.cover);
            final Alignment align = Alignment(ax, ay);

            Widget previewImg;
            if (imgPath.startsWith('http')) {
              previewImg = Image.network(
                imgPath,
                fit: boxFit,
                alignment: align,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, __, ___) => const Center(
                  child: Text('Image load error', style: TextStyle(color: Colors.redAccent)),
                ),
              );
            } else if (File(imgPath).existsSync()) {
              previewImg = Image.file(
                File(imgPath),
                fit: boxFit,
                alignment: align,
                width: double.infinity,
                height: double.infinity,
              );
            } else {
              previewImg = const Center(
                child: Text('Wallpaper file not found', style: TextStyle(color: Colors.redAccent)),
              );
            }

            return Dialog(
              backgroundColor: const Color(0xFF0B1120),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: widget.accentColor.withOpacity(0.6), width: 1.5),
              ),
              child: Container(
                width: 640,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'ADJUST & CROP WALLPAPER (16:9 TV FRAME)',
                          style: TextStyle(
                            color: widget.accentColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            letterSpacing: 1.2,
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Drag inside the preview to move the visible area. Use Zoom slider for extra crop.',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          border: Border.all(color: widget.accentColor.withOpacity(0.5)),
                        ),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: GestureDetector(
                            onPanUpdate: (d) {
                              setModalState(() {
                                ax = (ax - d.delta.dx / 150.0).clamp(-1.0, 1.0);
                                ay = (ay - d.delta.dy / 90.0).clamp(-1.0, 1.0);
                              });
                            },
                            child: ClipRect(
                              child: Transform.scale(
                                scale: zoom,
                                alignment: align,
                                child: previewImg,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Text('Fit:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        const SizedBox(width: 10),
                        ...['cover', 'contain', 'fill'].map((m) {
                          final active = fitMode == m;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(m.toUpperCase()),
                              selected: active,
                              selectedColor: widget.accentColor,
                              backgroundColor: const Color(0xFF1E293B),
                              labelStyle: TextStyle(
                                color: active ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                              onSelected: (_) => setModalState(() => fitMode = m),
                            ),
                          );
                        }),
                        const Spacer(),
                        Text(
                          'X:${ax.toStringAsFixed(2)} Y:${ay.toStringAsFixed(2)}',
                          style: const TextStyle(color: Colors.white54, fontSize: 11, fontFamily: 'monospace'),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text('Zoom (${zoom.toStringAsFixed(2)}x):', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        Expanded(
                          child: Slider(
                            value: zoom,
                            min: 1.0,
                            max: 2.5,
                            divisions: 30,
                            activeColor: widget.accentColor,
                            onChanged: (v) => setModalState(() => zoom = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
                            setModalState(() {
                              fitMode = 'cover';
                              ax = 0.0;
                              ay = 0.0;
                              zoom = 1.0;
                            });
                          },
                          child: const Text('Reset Center', style: TextStyle(color: Colors.white70)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: widget.accentColor,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () async {
                            await widget.onUpdateWallpaperAdjust(fitMode, ax, ay, zoom);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Save & Apply', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasWp = widget.activeWallpaperPath.isNotEmpty || _wallpaperCtrl.text.trim().isNotEmpty;

    return Container(
      color: Colors.black.withOpacity(0.75),
      child: Center(
        child: Container(
          width: 740,
          constraints: const BoxConstraints(maxHeight: 620),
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
                      Row(
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: widget.showLiveLogs ? widget.accentColor : Colors.white70,
                              side: BorderSide(
                                color: widget.showLiveLogs ? widget.accentColor : Colors.white24,
                              ),
                            ),
                            onPressed: widget.onToggleLiveLogs,
                            icon: const Icon(Icons.terminal_rounded, size: 17),
                            label: Text(widget.showLiveLogs ? 'Logs: ON' : 'Live Logs'),
                          ),
                          const SizedBox(width: 8),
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
                    ],
                  ),
                ),
                const SizedBox(height: 16),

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

                const Text(
                  'WALLPAPER MANAGER (Browse / Link / Adjust Crop)',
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
                          final result = await Process.run("zenity", [
                            "--file-selection",
                            "--file-filter=Images (png jpg jpeg webp) | *.png *.jpg *.jpeg *.webp"
                          ]);
                          if (result.exitCode == 0) {
                            final path = result.stdout.toString().trim();
                            if (path.isNotEmpty) {
                              _wallpaperCtrl.text = path;
                              await widget.onSetWallpaperUrl(path);
                              if (mounted) _openWallpaperAdjustDialog();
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
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      ),
                      onPressed: () async {
                        if (_wallpaperCtrl.text.trim().isNotEmpty) {
                          await widget.onSetWallpaperUrl(_wallpaperCtrl.text.trim());
                        }
                      },
                      child: const Text('Apply', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: widget.accentColor,
                        side: BorderSide(color: widget.accentColor.withOpacity(0.6)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                      ),
                      onPressed: hasWp ? _openWallpaperAdjustDialog : null,
                      icon: const Icon(Icons.crop_rounded, size: 17),
                      label: const Text('Adjust'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      ),
                      onPressed: () {
                        _wallpaperCtrl.clear();
                        widget.onClearWallpaper();
                      },
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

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
                    'Tip: Press D (or Ctrl+D) for Console | Ctrl+L (or F11) for Live Logs',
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
