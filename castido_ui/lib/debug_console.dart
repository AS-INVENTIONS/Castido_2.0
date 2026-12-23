import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_paths.dart';
import 'castido_logger.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'theme_vault.dart';
import 'theme_store.dart';
import 'qr_showcase.dart';
import 'guest_manager.dart';
import 'profile_manager.dart';
import 'apps_manager.dart';
import 'isolation_manager.dart';

class CastidoDebugConsole extends StatefulWidget {
  final String serverIp;
  final int serverPort;
  final String adminToken;
  final CastidoGuestManager guestManager;
  final CastidoProfileManager profileManager;
  final String initialTab;
  final String activeThemeId;
  final String currentThemeName;
  final String? lastError;
  final Color accentColor;
  final String activeWallpaperPath;
  final bool isDefaultWallpaperLocked;
  final List<String> homeAppNames;
  final bool isGuestSession;
  final bool guestAllowThemes;
  final VoidCallback? onRequestAdminUnlock;
  final String wallpaperFit;
  final double wallpaperAlignX;
  final double wallpaperAlignY;
  final double wallpaperZoom;
  final bool showLiveLogs;
  final bool hasThemeAudio;
  final bool hasThemeVideo;
  final bool themeAudioMuted;
  final bool themeVideoPaused;
  final double bootSoundVolume;
  final Future<Map<String, dynamic>> Function(List<dynamic> segments, bool asGuest) onTestBatch;
  final List<Map<String, dynamic>> themeSettingsSchema;
  final Map<String, dynamic> userPrefs;
  final VoidCallback onClose;
  final VoidCallback onReload;
  final Future<void> Function(CastidoThemeEntry entry) onActivateTheme;
  final Future<String?> Function(String zipPath) onInstallThemeZip;
  final Future<void> Function(CastidoThemeEntry entry) onDeleteTheme;
  final Future<void> Function(String url) onSetWallpaperUrl;
  final Future<void> Function(String fit, double alignX, double alignY, double zoom) onUpdateWallpaperAdjust;
  final Future<void> Function() onClearWallpaper;
  final ValueChanged<bool> onToggleThemeAudioMute;
  final ValueChanged<bool> onToggleThemeVideoPause;
  final void Function(String key, dynamic value) onUpdateCustomPref;
  final VoidCallback onToggleLiveLogs;
  final void Function(String cmd) onRunSystemTool;
  final void Function(String action) onSystemAction;
  final VoidCallback onGuestChanged;
  final VoidCallback onShowGuestQrOnTv;
  final VoidCallback onShowPairingQrOnTv;
  final VoidCallback onAppsChanged;
  final ValueChanged<double> onBootSoundVolumeChanged;
  final VoidCallback onTestBootSound;


  const CastidoDebugConsole({
    super.key,
    required this.serverIp,
    required this.serverPort,
    required this.adminToken,
    required this.guestManager,
    required this.profileManager,
    this.initialTab = 'console',
    required this.activeThemeId,
    required this.currentThemeName,
    required this.lastError,
    required this.accentColor,
    required this.activeWallpaperPath,
    this.isDefaultWallpaperLocked = false,
    this.homeAppNames = const [],
    this.isGuestSession = false,
    this.guestAllowThemes = false,
    this.onRequestAdminUnlock,
    required this.wallpaperFit,
    required this.wallpaperAlignX,
    required this.wallpaperAlignY,
    required this.wallpaperZoom,
    required this.showLiveLogs,
    required this.hasThemeAudio,
    required this.hasThemeVideo,
    required this.themeAudioMuted,
    required this.themeVideoPaused,
    required this.bootSoundVolume,

    required this.themeSettingsSchema,
    required this.userPrefs,
    required this.onClose,
    required this.onReload,
    required this.onActivateTheme,
    required this.onInstallThemeZip,
    required this.onDeleteTheme,
    required this.onSetWallpaperUrl,
    required this.onUpdateWallpaperAdjust,
    required this.onClearWallpaper,
    required this.onToggleThemeAudioMute,
    required this.onToggleThemeVideoPause,
    required this.onUpdateCustomPref,
    required this.onToggleLiveLogs,
    required this.onRunSystemTool,
    required this.onSystemAction,
    required this.onGuestChanged,
    required this.onShowGuestQrOnTv,
    required this.onShowPairingQrOnTv,
    required this.onAppsChanged,
    required this.onBootSoundVolumeChanged,
    required this.onTestBootSound,
    required this.onTestBatch,
  });

  @override
  State<CastidoDebugConsole> createState() => _CastidoDebugConsoleState();
}

class _CastidoDebugConsoleState extends State<CastidoDebugConsole> {
  final TextEditingController _wallpaperCtrl = TextEditingController();
  final TextEditingController _wifiSsidCtrl = TextEditingController();
  final TextEditingController _wifiPassCtrl = TextEditingController();
  final TextEditingController _adminPwCtrl = TextEditingController();
  Timer? _pairCountdownTimer;
  final ScrollController _logScrollCtrl = ScrollController();
  List<CastidoThemeEntry> _themes = [];
  late String _activeTab;
  bool _copied = false;
  bool _showToken = false;
  bool _installing = false;
  bool _showStoreSubTab = false;
  late double _bootVol;
  final TextEditingController _batchCtrl = TextEditingController(
    text: '[{"action":"nav","dir":"right"},{"action":"vol","op":"vol_up"},{"action":"osd","message":"Batch Engine OK!"},{"action":"home"}]',
  );
  String? _batchTestResult;
  bool _batchTestOk = true;
  late CastidoIsolationStatus _isolationStatus;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    if (widget.isGuestSession) {
      if (_activeTab == 'ui_manager' && !widget.guestAllowThemes) {
        _activeTab = 'apps';
      } else if (!const {'ui_manager', 'apps', 'settings'}.contains(_activeTab)) {
        _activeTab = 'apps';
      }
    }
    _bootVol = widget.bootSoundVolume.clamp(0.0, 1.0);

    _isolationStatus = CastidoIsolationManager.inspectSync();
    _wallpaperCtrl.text = widget.activeWallpaperPath;
    _wifiSsidCtrl.text = widget.guestManager.config.wifiSsid;
    _wifiPassCtrl.text = widget.guestManager.config.wifiPassword;
    _scanThemes();
  }

  void _scanThemes() {
    setState(() {
      _themes = CastidoThemeVault.scanAll();
    });
  }

  @override
  void dispose() {
    _wallpaperCtrl.dispose();
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    _adminPwCtrl.dispose();
    _batchCtrl.dispose();
    _pairCountdownTimer?.cancel();
    _logScrollCtrl.dispose();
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

  Widget _tabButton(String id, IconData icon, String label) {
    final active = _activeTab == id;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          if (id == 'ui_manager') _scanThemes();
          setState(() => _activeTab = id);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? widget.accentColor : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: active ? Colors.black : Colors.white60),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: active ? Colors.black : Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUiManagerTab() {
    if (widget.isGuestSession && !widget.guestAllowThemes) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF131D33),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.amber.withOpacity(0.5)),
        ),
        child: const Column(
          children: [
            Icon(Icons.lock_rounded, color: Colors.amber, size: 36),
            SizedBox(height: 10),
            Text(
              'Theme switching is disabled in Guest Mode by the TV Owner.',
              style: TextStyle(color: Colors.amber, fontSize: 13, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.isGuestSession) ...[
          Row(
            children: [
              ChoiceChip(
                label: const Text('Installed Themes'),
                selected: !_showStoreSubTab,
                selectedColor: widget.accentColor,
                backgroundColor: const Color(0xFF131D33),
                labelStyle: TextStyle(color: !_showStoreSubTab ? Colors.black : Colors.white70, fontWeight: FontWeight.bold, fontSize: 12),
                onSelected: (_) => setState(() => _showStoreSubTab = false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: Icon(Icons.cloud_download_rounded, size: 15, color: _showStoreSubTab ? Colors.black : widget.accentColor),
                label: const Text('GitHub Theme Store'),
                selected: _showStoreSubTab,
                selectedColor: widget.accentColor,
                backgroundColor: const Color(0xFF131D33),
                labelStyle: TextStyle(color: _showStoreSubTab ? Colors.black : Colors.white70, fontWeight: FontWeight.bold, fontSize: 12),
                onSelected: (_) => setState(() => _showStoreSubTab = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (!widget.isGuestSession && _showStoreSubTab)
          CastidoThemeStoreView(
            accentColor: widget.accentColor,
            onActivateTheme: widget.onActivateTheme,
          )
        else ...[
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'INSTALLED THEMES & PRESETS (${_themes.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _scanThemes,
                  icon: Icon(Icons.refresh_rounded, size: 16, color: widget.accentColor),
                  label: Text('Refresh', style: TextStyle(color: widget.accentColor, fontSize: 12)),
                ),
                if (!widget.isGuestSession) ...[
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accentColor,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  onPressed: _installing
                      ? null
                      : () async {
                          try {
                            final result = await Process.run('zenity', [
                              '--file-selection',
                              '--title=Select Castido Theme Bundle (.zip)',
                              '--file-filter=Castido Theme (*.zip *.castido) | *.zip *.castido',
                            ]);
                            if (result.exitCode == 0) {
                              final zipPath = result.stdout.toString().trim();
                              if (zipPath.isNotEmpty) {
                                setState(() => _installing = true);
                                final err = await widget.onInstallThemeZip(zipPath);
                                if (mounted) {
                                  setState(() => _installing = false);
                                  _scanThemes();
                                  if (err != null) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(backgroundColor: const Color(0xFF3F0D0D), content: Text(err, style: const TextStyle(color: Colors.redAccent))),
                                    );
                                  }
                                }
                              }
                            }
                          } catch (_) {}
                        },
                  icon: Icon(_installing ? Icons.hourglass_top_rounded : Icons.archive_rounded, size: 16),
                  label: Text(_installing ? 'Installing...' : '+ Install .zip', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_themes.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No themes found.', style: TextStyle(color: Colors.white38))),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: 1.42,
            ),
            itemCount: _themes.length,
            itemBuilder: (context, idx) {
              final entry = _themes[idx];
              final isActive = entry.id == widget.activeThemeId || entry.name == widget.currentThemeName;
              final hasPreview = entry.previewImagePath.isNotEmpty && File(entry.previewImagePath).existsSync();

              return Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive ? widget.accentColor : Colors.white12,
                    width: isActive ? 2.0 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasPreview)
                              Image.file(File(entry.previewImagePath), fit: BoxFit.cover)
                            else
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: entry.bgColors.length >= 2
                                        ? entry.bgColors
                                        : [entry.bgColors.first, const Color(0xFF020617)],
                                  ),
                                ),
                                child: Center(
                                  child: Icon(
                                    entry.mode == 'eval' ? Icons.auto_awesome_rounded : Icons.palette_rounded,
                                    size: 32,
                                    color: entry.accentColor.withOpacity(0.85),
                                  ),
                                ),
                              ),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: Row(
                                children: [
                                  _miniBadge(entry.mode.toUpperCase(), entry.accentColor),
                                  if (entry.hasVideo) ...[
                                    const SizedBox(width: 4),
                                    _miniBadge('VIDEO', const Color(0xFFFFB703)),
                                  ],
                                  if (entry.hasAudio) ...[
                                    const SizedBox(width: 4),
                                    _miniBadge('AUDIO', const Color(0xFF38EF7D)),
                                  ],
                                ],
                              ),
                            ),
                            if (isActive)
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: widget.accentColor,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'ACTIVE',
                                    style: TextStyle(color: Colors.black, fontSize: 10, fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                Text(
                                  entry.isBuiltIn ? 'Built-in Preset' : 'Installed Vault Theme',
                                  style: const TextStyle(color: Colors.white38, fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                          if (!widget.isGuestSession && !entry.isBuiltIn)
                            IconButton(
                              tooltip: 'Uninstall Theme',
                              onPressed: () async {
                                await widget.onDeleteTheme(entry);
                                _scanThemes();
                              },
                              icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                            ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isActive ? const Color(0xFF1E293B) : widget.accentColor,
                              foregroundColor: isActive ? Colors.white60 : Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onPressed: () => widget.onActivateTheme(entry),
                            child: Text(isActive ? 'Reload' : 'Apply', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _miniBadge(String txt, Color col) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.70),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: col.withOpacity(0.7), width: 0.8),
      ),
      child: Text(txt, style: TextStyle(color: col, fontSize: 9, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildSettingsTab() {
    final bool hasAnySystem = widget.hasThemeAudio || widget.hasThemeVideo;
    final bool hasDesignerSettings = widget.themeSettingsSchema.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!hasAnySystem && !hasDesignerSettings)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: const Column(
              children: [
                Icon(Icons.tune_rounded, color: Colors.white38, size: 36),
                SizedBox(height: 10),
                Text(
                  'No configurable audio, video, or custom settings in this active theme.',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        if (hasAnySystem) ...[
          const Text(
            'ACTIVE MEDIA & SYSTEM ESSENTIALS',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                if (widget.hasThemeAudio)
                  SwitchListTile(
                    activeColor: widget.accentColor,
                    secondary: Icon(
                      widget.themeAudioMuted ? Icons.music_off_rounded : Icons.music_note_rounded,
                      color: widget.accentColor,
                    ),
                    title: const Text('Mute Theme Audio (Startup & Ambient)', style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text('Silence background & startup audio for this theme', style: TextStyle(color: Colors.white38, fontSize: 11)),
                    value: widget.themeAudioMuted,
                    onChanged: widget.onToggleThemeAudioMute,
                  ),
                if (widget.hasThemeVideo)
                  SwitchListTile(
                    activeColor: widget.accentColor,
                    secondary: Icon(
                      widget.themeVideoPaused ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded,
                      color: widget.accentColor,
                    ),
                    title: const Text('Pause Theme Video', style: TextStyle(color: Colors.white, fontSize: 13)),
                    subtitle: const Text('Freeze video wallpaper / overlay frames', style: TextStyle(color: Colors.white38, fontSize: 11)),
                    value: widget.themeVideoPaused,
                    onChanged: widget.onToggleThemeVideoPause,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (hasDesignerSettings) ...[
          const Text(
            'THEME DESIGNER CONFIGURATION',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF131D33),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: widget.themeSettingsSchema.map((item) {
                final String key = (item['key'] ?? '').toString();
                final String label = (item['label'] ?? key).toString();
                final String type = (item['type'] ?? 'toggle').toString();
                final dynamic currentVal = widget.userPrefs.containsKey(key)
                    ? widget.userPrefs[key]
                    : item['default'];

                if (type == 'slider') {
                  final double minV = (item['min'] as num?)?.toDouble() ?? 0.0;
                  final double maxV = (item['max'] as num?)?.toDouble() ?? 1.0;
                  final double v = ((currentVal as num?)?.toDouble() ?? minV).clamp(minV, maxV);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                            Text(v.toStringAsFixed(2), style: TextStyle(color: widget.accentColor, fontSize: 12, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        Slider(
                          value: v,
                          min: minV,
                          max: maxV,
                          activeColor: widget.accentColor,
                          onChanged: (nv) => widget.onUpdateCustomPref(key, nv),
                        ),
                      ],
                    ),
                  );
                }

                if (type == 'select' && item['options'] is List) {
                  final opts = (item['options'] as List).map((e) => e.toString()).toList();
                  final String sel = (currentVal ?? (opts.isNotEmpty ? opts.first : '')).toString();
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: opts.map((o) {
                            final active = o == sel;
                            return ChoiceChip(
                              label: Text(o),
                              selected: active,
                              selectedColor: widget.accentColor,
                              backgroundColor: const Color(0xFF1E293B),
                              labelStyle: TextStyle(color: active ? Colors.black : Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                              onSelected: (_) => widget.onUpdateCustomPref(key, o),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  );
                }

                if (type == 'button') {
                  final String btnText = (item['buttonText'] ?? 'Run').toString();
                  final bool isDanger = item['danger'] == true;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDanger ? Colors.redAccent.withOpacity(0.18) : widget.accentColor,
                            foregroundColor: isDanger ? Colors.redAccent : Colors.black,
                            side: isDanger ? const BorderSide(color: Colors.redAccent) : null,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          ),
                          onPressed: () async {
                            final act = (item['action'] ?? '').toString().toLowerCase();
                            if (act == 'reset_prefix') {
                              final prefix = (item['prefix'] ?? '').toString();
                              if (prefix.isNotEmpty) {
                                final keys = widget.userPrefs.keys.where((k) => k.startsWith(prefix)).toList();
                                for (final k in keys) {
                                  widget.onUpdateCustomPref(k, 0);
                                }
                              }
                            } else if (act == 'batch' && item['segments'] is List) {
                              await widget.onTestBatch(item['segments'] as List, false);
                            } else if (key.isNotEmpty) {
                              widget.onUpdateCustomPref(key, DateTime.now().millisecondsSinceEpoch);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context)
                                ..clearSnackBars()
                                ..showSnackBar(SnackBar(
                                  backgroundColor: const Color(0xFF0F172A),
                                  content: Text('$label — Done!', style: TextStyle(color: widget.accentColor)),
                                ));
                            }
                          },
                          icon: Icon(isDanger ? Icons.restart_alt_rounded : Icons.bolt_rounded, size: 16),
                          label: Text(btnText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                }

                final bool bVal = currentVal == true;
                return SwitchListTile(
                  activeColor: widget.accentColor,
                  title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
                  value: bVal,
                  onChanged: (nv) => widget.onUpdateCustomPref(key, nv),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildGuestTab() {
    final cfg = widget.guestManager.config;
    final remoteUrl = widget.guestManager.buildGuestRemoteUrl(widget.serverIp, widget.serverPort);
    final wifiQr = widget.guestManager.buildWifiQrPayload();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: cfg.enabled ? widget.accentColor.withOpacity(0.6) : Colors.white12,
            ),
          ),
          child: SwitchListTile(
            activeColor: widget.accentColor,
            secondary: Icon(
              Icons.qr_code_2_rounded,
              color: cfg.enabled ? widget.accentColor : Colors.white38,
              size: 28,
            ),
            title: const Text(
              'Enable Smart Guest Mode (Persists Across Reboots)',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: Text(
              cfg.enabled
                  ? 'Guest Server ACTIVE • Token: ${cfg.guestToken}'
                  : 'Turn ON to generate scannable Guest Remote QR',
              style: TextStyle(color: cfg.enabled ? widget.accentColor : Colors.white38, fontSize: 11),
            ),
            value: cfg.enabled,
            onChanged: (val) async {
              await widget.guestManager.setEnabled(val);
              _wifiSsidCtrl.text = widget.guestManager.config.wifiSsid;
              setState(() {});
              widget.onGuestChanged();
            },
          ),
        ),
        const SizedBox(height: 16),

        if (cfg.enabled) ...[
          CastidoGuestQrDrawer(
            guestManager: widget.guestManager,
            serverIp: widget.serverIp,
            serverPort: widget.serverPort,
            accentColor: widget.accentColor,
            onGuestChanged: () {
              setState(() {});
              widget.onGuestChanged();
            },
            onShowFullTvQr: widget.onShowGuestQrOnTv,
          ),
          const SizedBox(height: 16),
        ],

        const Text(
          'PERMITTED APPS IN GUEST MODE (ALLOWLIST)',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Only checked apps are visible, launchable, and manageable for guests:',
                style: TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 10),
              if (widget.guestManager.config.allowedApps.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('No apps allowed yet. Add apps from the APPS tab or below.', style: TextStyle(color: Colors.amber, fontSize: 11)),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.guestManager.config.allowedApps.map((name) {
                    return Chip(
                      backgroundColor: widget.accentColor.withOpacity(0.18),
                      side: BorderSide(color: widget.accentColor.withOpacity(0.6)),
                      avatar: CircleAvatar(
                        backgroundColor: widget.accentColor,
                        radius: 10,
                        child: const Icon(Icons.check, size: 12, color: Colors.black),
                      ),
                      label: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                      deleteIcon: const Icon(Icons.close_rounded, size: 16, color: Colors.redAccent),
                      onDeleted: () async {
                        final list = List<String>.from(widget.guestManager.config.allowedApps);
                        list.removeWhere((a) => a.toLowerCase() == name.toLowerCase());
                        await widget.guestManager.updatePermissions(allowedApps: list);
                        setState(() {});
                        widget.onGuestChanged();
                      },
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'GUEST PERMISSIONS (ADMIN LOCKS SENSITIVE CONTROLS)',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            children: [
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow D-Pad Navigation (Up / Down / Left / Right / OK)', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: cfg.allowDpad,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowDpad: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow Virtual Touchpad (Execution-Gated Mouse)', style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('Blocks clicks on Terminals, Debug Console & Admin Zones (Permission Denied!)', style: TextStyle(color: Colors.white38, fontSize: 11)),
                value: cfg.allowTouchpad,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowTouchpad: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow Keyboard Input (Safe Search & Text)', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: cfg.allowKeyboard,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowKeyboard: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow Guests to Open TV QR Popup (Read-Only)', style: TextStyle(color: Colors.white, fontSize: 13)),
                subtitle: const Text('NavBar QR button opens full-screen Guest QR without Kick/Rotate controls', style: TextStyle(color: Colors.white38, fontSize: 11)),
                value: cfg.allowShareQr,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowShareQr: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow TV Volume Controls (Vol -, Mute, Vol +)', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: cfg.allowVolume,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowVolume: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow Switching Installed Themes', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: cfg.allowThemes,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowThemes: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              SwitchListTile(
                activeColor: widget.accentColor,
                title: const Text('Allow Wallpaper URL Suggestion', style: TextStyle(color: Colors.white, fontSize: 13)),
                value: cfg.allowWallpaper,
                onChanged: (v) async {
                  await widget.guestManager.updatePermissions(allowWallpaper: v);
                  setState(() {});
                  widget.onGuestChanged();
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, size: 14, color: Colors.redAccent),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Always locked for Guests: Admin Terminal, Debug Console, Settings, Power Off, Reboot, Scripts & .zip Install.',
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'KERNEL & INPUT ISOLATION AUDIT',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _isolationStatus.isKernelEnforced
                  ? const Color(0xFF38EF7D).withOpacity(0.55)
                  : Colors.amber.withOpacity(0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _isolationStatus.isKernelEnforced ? Icons.verified_user_rounded : Icons.security_rounded,
                    size: 18,
                    color: _isolationStatus.isKernelEnforced ? const Color(0xFF38EF7D) : Colors.amber,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isolationStatus.isKernelEnforced
                        ? 'Kernel UID Isolation ACTIVE (castido_guest UID ${_isolationStatus.guestUid})'
                        : 'Host Dev Mode (App Shields Active • ISO Script Enforces Kernel UID)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _isolationStatus.isKernelEnforced ? const Color(0xFF38EF7D) : Colors.amber,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Shell User: ${_isolationStatus.currentUser} (UID ${_isolationStatus.currentUid})  •  Base Dir Mode: ${_isolationStatus.baseDirMode}  •  Sensitive Configs 600: ${_isolationStatus.sensitiveFilesLocked ? "YES" : "HOST-DEV"}',
                style: const TextStyle(color: Colors.white60, fontSize: 11, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 4),
              const Text(
                'Active Protections: Execution Gate + Permission Denied Popup • Terminal/Logo Shield • Kernel UID Ready',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfileTab() {
    final pm = widget.profileManager;
    final pairing = pm.activePairing;
    final pairingValid = pairing != null && !pairing.isExpired;
    final pairPayload = pairingValid ? pm.buildPairingQrPayload(widget.serverIp, widget.serverPort) : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Hero TV Identity & Quick Pairing Banner
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [widget.accentColor.withOpacity(0.16), const Color(0xFF131D33)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: widget.accentColor.withOpacity(0.45)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: widget.accentColor.withOpacity(0.18),
                child: Icon(Icons.verified_user_rounded, color: widget.accentColor, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(pm.tvId, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, letterSpacing: 1.2)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: (pm.hasAdminPassword ? const Color(0xFF38EF7D) : Colors.amber).withOpacity(0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: pm.hasAdminPassword ? const Color(0xFF38EF7D) : Colors.amber),
                          ),
                          child: Text(
                            pm.hasAdminPassword ? 'PBKDF2 LOCKED' : 'NO PASSWORD',
                            style: TextStyle(color: pm.hasAdminPassword ? const Color(0xFF38EF7D) : Colors.amber, fontSize: 9.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Ed25519 Zero-Trust Vault  •  ${pm.pairedDevices.length} Paired Device(s)',
                      style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (!pairingValid)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accentColor,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  onPressed: () {
                    pm.startPairingWindow();
                    _pairCountdownTimer?.cancel();
                    _pairCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
                      if (!mounted || pm.activePairing == null || pm.activePairing!.isExpired) {
                        _pairCountdownTimer?.cancel();
                      }
                      if (mounted) setState(() {});
                    });
                    setState(() {});
                  },
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: const Text('Pair Device', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
            ],
          ),
        ),

        if (pairingValid) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1729),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: widget.accentColor.withOpacity(0.5)),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: QrImageView(
                    data: pairPayload,
                    version: QrVersions.auto,
                    size: 118,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(6),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PAIRING CODE: ${pairing.code}', style: TextStyle(color: widget.accentColor, fontWeight: FontWeight.w900, fontSize: 14, fontFamily: 'monospace')),
                      const SizedBox(height: 4),
                      Text('Expires in ${pairing.remainingSeconds}s (Single-use Ed25519 handshake)', style: const TextStyle(color: Colors.amber, fontSize: 11)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black),
                            onPressed: widget.onShowPairingQrOnTv,
                            icon: const Icon(Icons.tv_rounded, size: 15),
                            label: const Text('Show on TV', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: widget.accentColor, side: BorderSide(color: widget.accentColor)),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: pairPayload));
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(backgroundColor: const Color(0xFF0F172A), content: Text('Pairing URI copied!', style: TextStyle(color: widget.accentColor))),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded, size: 15),
                            label: const Text('Copy URI', style: TextStyle(fontSize: 11)),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent, side: const BorderSide(color: Colors.redAccent)),
                            onPressed: () {
                              pm.cancelPairingWindow();
                              _pairCountdownTimer?.cancel();
                              setState(() {});
                            },
                            child: const Text('Cancel', style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

        // 2-Column Clean Security Grid
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left: Admin Lock + Legacy Dev API
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ADMIN LOCK & DEV API', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _adminPwCtrl,
                            obscureText: true,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                            decoration: const InputDecoration(
                              hintText: 'Set / Change Password',
                              hintStyle: TextStyle(color: Colors.white38, fontSize: 11.5),
                              isDense: true,
                              filled: true,
                              fillColor: Color(0xFF090F1D),
                              border: OutlineInputBorder(borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11)),
                          onPressed: () async {
                            if (_adminPwCtrl.text.trim().isEmpty) return;
                            await pm.setAdminPassword(_adminPwCtrl.text.trim());
                            _adminPwCtrl.clear();
                            setState(() {});
                          },
                          child: const Text('Save', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                        if (pm.hasAdminPassword) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Clear Password',
                            onPressed: () async {
                              await pm.setAdminPassword('');
                              setState(() {});
                            },
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                          ),
                        ],
                      ],
                    ),
                    if (pm.hasAdminPassword)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        activeColor: widget.accentColor,
                        title: const Text('Lock Control Center', style: TextStyle(color: Colors.white, fontSize: 12)),
                        value: pm.lockConsoleWithPassword,
                        onChanged: (v) async {
                          await pm.setConsoleLock(v);
                          setState(() {});
                        },
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      activeColor: widget.accentColor,
                      title: const Text('Legacy Dev Portal Token', style: TextStyle(color: Colors.white, fontSize: 12)),
                      value: pm.allowLegacyDevToken,
                      onChanged: (v) async {
                        await pm.setAllowLegacyDevToken(v);
                        setState(() {});
                      },
                    ),
                    if (pm.allowLegacyDevToken) ...[
                      const Divider(color: Colors.white10, height: 12),
                      SelectableText('http://${widget.serverIp}:${widget.serverPort}', style: TextStyle(color: widget.accentColor, fontSize: 11.5, fontFamily: 'monospace')),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _showToken ? 'Token: ${widget.adminToken}' : 'Token: ••••••••••••••••',
                              style: const TextStyle(color: Colors.white54, fontSize: 11, fontFamily: 'monospace'),
                            ),
                          ),
                          InkWell(
                            onTap: () => setState(() => _showToken = !_showToken),
                            child: Icon(_showToken ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 15, color: widget.accentColor),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => Clipboard.setData(ClipboardData(text: widget.adminToken)),
                            child: Icon(Icons.copy_rounded, size: 15, color: widget.accentColor),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            // Right: Trusted Paired Devices
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF131D33),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('PAIRED DEVICES (${pm.pairedDevices.length})', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.1)),
                        if (pm.pairedDevices.isNotEmpty)
                          InkWell(
                            onTap: () async {
                              await pm.revokeAllDevices();
                              setState(() {});
                            },
                            child: const Text('Revoke All', style: TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (pm.pairedDevices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No devices paired yet.\nClick "Pair Device" above to connect.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white38, fontSize: 11.5),
                          ),
                        ),
                      )
                    else
                      ...pm.pairedDevices.map((d) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF090F1D),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white10),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.smartphone_rounded, color: widget.accentColor, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(d.deviceName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                      Text('Seen: ${d.lastSeen}', style: const TextStyle(color: Colors.white38, fontSize: 10)),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    await pm.revokeDevice(d.deviceId);
                                    setState(() {});
                                  },
                                  child: const Text('Revoke', style: TextStyle(color: Colors.redAccent, fontSize: 11)),
                                ),
                              ],
                            ),
                          )),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLogsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'SYSTEM & EVAL LIVE LOGS',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2),
            ),
            Row(
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _copied ? const Color(0xFF38EF7D) : widget.accentColor,
                    side: BorderSide(color: _copied ? const Color(0xFF38EF7D) : widget.accentColor.withOpacity(0.5)),
                  ),
                  onPressed: () async {
                    final txt = CastidoLogger.exportText();
                    if (txt.isEmpty) return;
                    await Clipboard.setData(ClipboardData(text: txt));
                    if (mounted) {
                      setState(() => _copied = true);
                      Future.delayed(const Duration(seconds: 2), () {
                        if (mounted) setState(() => _copied = false);
                      });
                    }
                  },
                  icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 16),
                  label: Text(_copied ? 'Copied!' : 'Copy All'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                  ),
                  onPressed: CastidoLogger.clear,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Clear'),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accentColor,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: widget.onToggleLiveLogs,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Float Mode', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 360,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF050912),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white12),
          ),
          child: ValueListenableBuilder<List<CastidoLogEntry>>(
            valueListenable: CastidoLogger.logs,
            builder: (context, entries, _) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_logScrollCtrl.hasClients) {
                  _logScrollCtrl.jumpTo(_logScrollCtrl.position.maxScrollExtent);
                }
              });
              if (entries.isEmpty) {
                return const Center(
                  child: Text('No logs yet.', style: TextStyle(color: Colors.white38, fontSize: 12)),
                );
              }
              return ListView.builder(
                controller: _logScrollCtrl,
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: SelectableText.rich(
                      TextSpan(
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.35),
                        children: [
                          TextSpan(text: '[${e.time}] ', style: const TextStyle(color: Colors.white38)),
                          TextSpan(
                            text: e.message,
                            style: TextStyle(color: CastidoLogger.levelColor(e.level, widget.accentColor)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _confirmPowerAction(String action, String label, Color color) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1120),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withOpacity(0.7)),
        ),
        title: Text('$label Castido OS?', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to $label this system now?', style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel', style: TextStyle(color: Colors.white60))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.onSystemAction(action);
    }
  }

  Widget _buildConsoleTab() {
    final bool hasWp = widget.activeWallpaperPath.isNotEmpty || _wallpaperCtrl.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Active Theme & Quick Reload Header Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [widget.accentColor.withOpacity(0.14), const Color(0xFF131D33)],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: widget.accentColor.withOpacity(0.35)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ACTIVE SHELL THEME', style: TextStyle(fontSize: 10.5, color: Colors.white54, letterSpacing: 1.4, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(widget.currentThemeName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Colors.white)),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.accentColor,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                onPressed: widget.onReload,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reload Theme', style: TextStyle(fontWeight: FontWeight.bold)),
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
              'Theme Error: ${widget.lastError}',
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ),

        // TV Audio & Power Card
        const Text('TV AUDIO & POWER', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _toolButton(Icons.volume_down_rounded, 'Vol -', () => widget.onSystemAction('vol_down')),
              _toolButton(Icons.volume_off_rounded, 'Mute', () => widget.onSystemAction('vol_mute')),
              _toolButton(Icons.volume_up_rounded, 'Vol +', () => widget.onSystemAction('vol_up')),
              _toolButton(Icons.restart_alt_rounded, 'Reboot', () => _confirmPowerAction('reboot', 'Reboot', Colors.amber)),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent.withOpacity(0.18),
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onPressed: () => _confirmPowerAction('power_off', 'Power Off', Colors.redAccent),
                icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                label: const Text('Power Off'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Boot Sound Slider Card (OFF <- Mid 50% -> MAX)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(
            children: [
              Icon(
                _bootVol <= 0.005
                    ? Icons.notifications_off_rounded
                    : (_bootVol >= 0.995 ? Icons.graphic_eq_rounded : Icons.volume_up_rounded),
                size: 19,
                color: _bootVol <= 0.005 ? Colors.redAccent : widget.accentColor,
              ),
              const SizedBox(width: 10),
              const Text(
                'Boot Sound',
                style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    activeTrackColor: _bootVol <= 0.005 ? Colors.redAccent : widget.accentColor,
                    inactiveTrackColor: Colors.white12,
                    thumbColor: _bootVol <= 0.005 ? Colors.redAccent : Colors.white,
                  ),
                  child: Slider(
                    value: _bootVol,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    onChanged: (v) {
                      setState(() => _bootVol = v);
                    },
                    onChangeEnd: (v) {
                      final snapped = v <= 0.025 ? 0.0 : (v >= 0.975 ? 1.0 : v);
                      setState(() => _bootVol = snapped);
                      widget.onBootSoundVolumeChanged(snapped);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 58,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _bootVol <= 0.005
                      ? Colors.redAccent.withOpacity(0.18)
                      : (_bootVol >= 0.995
                          ? const Color(0xFF38EF7D).withOpacity(0.20)
                          : widget.accentColor.withOpacity(0.18)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _bootVol <= 0.005
                        ? Colors.redAccent.withOpacity(0.7)
                        : (_bootVol >= 0.995
                            ? const Color(0xFF38EF7D).withOpacity(0.85)
                            : widget.accentColor.withOpacity(0.6)),
                  ),
                ),
                child: Text(
                  _bootVol <= 0.005
                      ? 'OFF'
                      : (_bootVol >= 0.995 ? 'MAX' : '${(_bootVol * 100).round()}%'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: _bootVol <= 0.005
                        ? Colors.redAccent
                        : (_bootVol >= 0.995 ? const Color(0xFF38EF7D) : widget.accentColor),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Preview Boot Sound',
                onPressed: _bootVol <= 0.005 ? null : widget.onTestBootSound,
                icon: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 20,
                  color: _bootVol <= 0.005 ? Colors.white24 : widget.accentColor,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Automation / Voice Segment Batch Gate Tester
        const Text('AUTOMATION & SEGMENT BATCH TESTER', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _batchCtrl,
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  hintText: '[{"action":"nav","dir":"right"},{"action":"reload"}]',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: const Color(0xFF090F1D),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber.withOpacity(0.18),
                      foregroundColor: Colors.amber,
                      side: const BorderSide(color: Colors.amber),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    onPressed: () async {
                      try {
                        final decoded = jsonDecode(_batchCtrl.text.trim());
                        if (decoded is! List) throw Exception('Expected JSON array');
                        final res = await widget.onTestBatch(decoded, true);
                        if (mounted) {
                          setState(() {
                            _batchTestOk = res['ok'] == true;
                            _batchTestResult = _batchTestOk
                                ? 'GUEST PASS: Executed ${res['executedCount']} segments'
                                : 'GUEST BLOCKED at segment #${res['blockedAtSegment']} (Executed ${res['executedCount']}): ${res['error']}';
                          });
                        }
                      } catch (e) {
                        if (mounted) {
                          setState(() {
                            _batchTestOk = false;
                            _batchTestResult = 'Invalid JSON: $e';
                          });
                        }
                      }
                    },
                    icon: const Icon(Icons.shield_outlined, size: 16),
                    label: const Text('Test as Guest', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.accentColor,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    onPressed: () async {
                      try {
                        final decoded = jsonDecode(_batchCtrl.text.trim());
                        if (decoded is! List) throw Exception('Expected JSON array');
                        final res = await widget.onTestBatch(decoded, false);
                        if (mounted) {
                          setState(() {
                            _batchTestOk = res['ok'] == true;
                            _batchTestResult = _batchTestOk
                                ? 'ADMIN PASS: Executed all ${res['executedCount']} segments'
                                : 'ADMIN BLOCKED at #${res['blockedAtSegment']}: ${res['error']}';
                          });
                        }
                      } catch (e) {
                        if (mounted) {
                          setState(() {
                            _batchTestOk = false;
                            _batchTestResult = 'Invalid JSON: $e';
                          });
                        }
                      }
                    },
                    icon: const Icon(Icons.verified_user_rounded, size: 16),
                    label: const Text('Test as Admin', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              if (_batchTestResult != null) ...[
                const SizedBox(height: 8),
                Text(
                  _batchTestResult!,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: _batchTestOk ? const Color(0xFF38EF7D) : Colors.redAccent,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Wallpaper Studio Card
        const Text('WALLPAPER STUDIO', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white70, letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF131D33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isDefaultWallpaperLocked
                  ? Colors.amber.withOpacity(0.55)
                  : Colors.white10,
            ),
          ),
          child: widget.isDefaultWallpaperLocked
              ? Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.amber.withOpacity(0.5)),
                      ),
                      child: const Icon(Icons.lock_rounded, color: Colors.amber, size: 22),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Default UI Wallpaper is Fixed & Locked',
                            style: TextStyle(color: Colors.amber, fontSize: 13, fontWeight: FontWeight.w800),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Built-in wallpaper (assets/images/wallpaper.png) cannot be changed, cropped, or cleared. Switch to a Custom Theme to customize wallpaper.',
                            style: TextStyle(color: Colors.white60, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Row(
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
                    hintText: 'Image URL (https://...) or local file path',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: const Color(0xFF090F1D),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: widget.accentColor, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14)),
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
        ),
        const SizedBox(height: 16),
        const Center(
          child: Text(
            'Shortcuts: D (Control Center)  •  G (Guest QR)  •  Ctrl+L (Live Logs)',
            style: TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final double boxWidth = math.min(820.0, screen.width * 0.92);
    final double boxHeight = math.min(620.0, screen.height * 0.88);

    return Container(
      color: Colors.black.withOpacity(0.75),
      child: Center(
        child: Container(
          width: boxWidth,
          height: boxHeight,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                            'CASTIDO 2.0 CONTROL CENTER',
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.isGuestSession) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.amber.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.amber.withOpacity(0.6)),
                          ),
                          child: const Text(
                            'GUEST MODE',
                            style: TextStyle(color: Colors.amber, fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.0),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (widget.onRequestAdminUnlock != null)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: widget.accentColor,
                              side: BorderSide(color: widget.accentColor.withOpacity(0.6)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            onPressed: widget.onRequestAdminUnlock,
                            icon: const Icon(Icons.lock_open_rounded, size: 15),
                            label: const Text('Admin Unlock', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                          ),
                        const SizedBox(width: 6),
                      ],
                      IconButton(
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF090F1D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white10),
                ),
                child: Row(
                  children: [
                    if (!widget.isGuestSession) _tabButton('console', Icons.dashboard_rounded, 'Console'),
                    if (!widget.isGuestSession || widget.guestAllowThemes)
                      _tabButton('ui_manager', Icons.grid_view_rounded, 'Themes'),
                    _tabButton('apps', Icons.apps_rounded, 'Apps'),
                    _tabButton('settings', Icons.tune_rounded, 'Settings'),
                    if (!widget.isGuestSession) _tabButton('guest', Icons.qr_code_2_rounded, 'Guest'),
                    if (!widget.isGuestSession) _tabButton('profile', Icons.verified_user_rounded, 'Profile'),
                    if (!widget.isGuestSession) _tabButton('logs', Icons.terminal_rounded, 'Logs'),
                  ],
                ),
              ),
              const Divider(color: Colors.white12, height: 24),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!widget.isGuestSession && _activeTab == 'console') _buildConsoleTab(),
                      if (_activeTab == 'ui_manager') _buildUiManagerTab(),
                      if (_activeTab == 'apps')
                        CastidoAppsTab(
                          accentColor: widget.accentColor,
                          onRunSystemTool: widget.onRunSystemTool,
                          onAppsChanged: widget.onAppsChanged,
                          homeAppNames: widget.homeAppNames,
                          isGuestSession: widget.isGuestSession,
                          guestAllowedApps: widget.guestManager.config.allowedApps,
                          guestManager: widget.guestManager,
                          onGuestChanged: widget.onGuestChanged,
                        ),
                      if (_activeTab == 'settings') _buildSettingsTab(),
                      if (!widget.isGuestSession && _activeTab == 'guest') _buildGuestTab(),
                      if (!widget.isGuestSession && _activeTab == 'profile') _buildProfileTab(),
                      if (!widget.isGuestSession && _activeTab == 'logs') _buildLogsTab(),
                    ],
                  ),
                ),
              ),
            ],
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
