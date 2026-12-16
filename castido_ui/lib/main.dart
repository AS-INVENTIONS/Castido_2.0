import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_paths.dart';
import 'castido_logger.dart';
import 'dev_server.dart';
import 'debug_console.dart';
import 'eval_canvas.dart';
import 'security_guard.dart';

void main() {
  runApp(const CastidoOSApp());
}

class CastidoOSApp extends StatelessWidget {
  const CastidoOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Castido 2.0 - Universal OS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF030508),
      ),
      home: const CastidoHomeScreen(),
    );
  }
}

class CastidoHomeScreen extends StatefulWidget {
  const CastidoHomeScreen({super.key});

  @override
  State<CastidoHomeScreen> createState() => _CastidoHomeScreenState();
}

class _CastidoHomeScreenState extends State<CastidoHomeScreen> {
  late Timer _clockTimer;
  late CastidoDevServer _devServer;
  String _timeString = '';
  String _dateString = '';

  // Debug Console & Error Tracking
  bool _showDebugConsole = false;
  bool _showLiveLogs = false;
  String? _lastJsonError;
  int _logoTapCount = 0;
  DateTime _lastLogoTap = DateTime.now();

  // Engine Mode: "canvas" or "eval"
  String _engineMode = "canvas";
  String _evalScript = "";
  String _evalSearchQuery = "";
  int _evalSelectedIndex = 0;

  // Theme State
  String _themeName = "Default Canvas";
  Color _accentColor = const Color(0xFF00E5FF);

  // Background Primitive
  Color _bgColor = const Color(0xFF030508);
  List<Color> _gradientColors = [];
  String _gradientDirection = "vertical";
  String _bgImageUrl = "";
  String _manualWallpaperPath = "";
  String _wallpaperFit = "cover";
  double _wallpaperAlignX = 0.0;
  double _wallpaperAlignY = 0.0;
  double _wallpaperZoom = 1.0;

  // Native Canvas Overlays & Apps
  List<Map<String, dynamic>> _overlays = [];
  String _mathCurve = "horizontal";
  String _formulaX = "";
  String _formulaY = "";
  double _originX = 0.5;
  double _originY = 0.62;
  double _spacing = 120.0;
  double _focusedScale = 1.35;
  double _unfocusedScale = 0.85;
  double _unfocusedOpacity = 0.75;
  String _cardShape = "rounded";
  double _cardRadius = 16.0;
  List<Map<String, dynamic>> _apps = [];

  // Protected AS-INVENTIONS Logo HUD
  String _logoAnchor = "top-left";
  double _logoOpacity = 0.95;
  String _logoTint = "auto";

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadFallbackDefaults();
    _loadWallpaperConfig();
    _loadExternalJsonTheme();
    _startDevServer();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _updateTime());
  }

  void _startDevServer() {
    _devServer = CastidoDevServer(
      port: 2026,
      getStatus: () => {
        'status': 'ok',
        'mode': _engineMode,
        'themeName': _themeName,
        'lastError': _lastJsonError,
      },
      onApplyThemeJson: (rawJson) async {
        try {
          jsonDecode(rawJson);
          await File(resolveCastidoPath('theme.json')).writeAsString(rawJson);
          await _loadExternalJsonTheme();
          return null;
        } catch (e) {
          setState(() => _lastJsonError = e.toString());
          return e.toString();
        }
      },
      onApplyPreset: (presetFile) async {
        final f = File(resolveCastidoPath('themes/$presetFile'));
        if (await f.exists()) {
          await File(resolveCastidoPath('theme.json')).writeAsString(await f.readAsString());
          await _loadExternalJsonTheme();
          return true;
        }
        return false;
      },
      onApplyWallpaperUrl: (url) async => await _applyWallpaperFromInput(url),
      onUploadWallpaperBytes: (bytes) async {
        final wpPath = resolveCastidoPath('cached_wallpaper.jpg');
        await File(wpPath).writeAsBytes(bytes);
        setState(() => _manualWallpaperPath = wpPath);
        await _saveWallpaperConfig();
        _notify("Wallpaper Uploaded & Saved Offline!");
      },
      onAction: (action, cmd) {
        _handleOverlayAction({'action': action, 'command': cmd});
      },
    );
    _devServer.start();
  }

  void _loadFallbackDefaults() {
    _apps = [
      {'name': 'YouTube', 'icon': 'play', 'color': const Color(0xFFFF334B), 'cmd': 'chromium --kiosk https://youtube.com/tv'},
      {'name': 'Live TV', 'icon': 'tv', 'color': const Color(0xFF0091FF), 'cmd': ''},
      {'name': 'XINO 4.0', 'icon': 'robot', 'color': const Color(0xFF00F5D4), 'cmd': ''},
      {'name': 'Media', 'icon': 'movie', 'color': const Color(0xFFB5179E), 'cmd': 'mpv'},
      {'name': 'Settings', 'icon': 'settings', 'color': const Color(0xFFFFB703), 'cmd': ''},
    ];
  }

  Future<void> _autoCacheOfflineWallpaper(String url) async {
    try {
      final request = await HttpClient().getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode == 200) {
        final bytes = await response.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        final wpPath = resolveCastidoPath('cached_wallpaper.jpg');
        await File(wpPath).writeAsBytes(bytes);
        if (mounted) setState(() => _bgImageUrl = wpPath);
      }
    } catch (_) {}
  }

  Future<void> _applyWallpaperFromInput(String input) async {
    if (input.startsWith('http')) {
      _notify("Downloading Wallpaper...");
      await _autoCacheOfflineWallpaper(input);
      setState(() => _manualWallpaperPath = resolveCastidoPath('cached_wallpaper.jpg'));
      await _saveWallpaperConfig();
      _notify("Wallpaper Saved Offline!");
    } else if (File(input).existsSync()) {
      setState(() => _manualWallpaperPath = input);
      await _saveWallpaperConfig();
      _notify("Local Wallpaper Applied!");
    } else {
      _notify("Invalid URL or File Path!");
    }
  }

  Future<void> _loadExternalJsonTheme() async {
    try {
      final file = File(resolveCastidoPath('theme.json'));
      if (await file.exists()) {
        final content = await file.readAsString();
        final dynamic data = jsonDecode(content);

        String loadedScript = data['script']?.toString() ?? '';
        final String scriptFile = data['scriptFile']?.toString() ?? '';
        if (loadedScript.isEmpty && scriptFile.isNotEmpty) {
          if (scriptFile.contains('..') || scriptFile.startsWith('/')) {
            throw Exception('Unsafe scriptFile path: $scriptFile');
          }
          final sFile = File(resolveCastidoPath(scriptFile));
          if (await sFile.exists()) {
            loadedScript = await sFile.readAsString();
          } else {
            throw Exception('Script file not found: $scriptFile');
          }
        }

        setState(() {
          _lastJsonError = null;
          _themeName = data['themeName'] ?? _themeName;
          _accentColor = _parseColor(data['accentColor'], fallback: _accentColor);

          _evalScript = loadedScript;
          _evalSearchQuery = '';
          _evalSelectedIndex = 0;
          _engineMode = (data['mode'] == 'eval' || _evalScript.isNotEmpty) ? 'eval' : 'canvas';

          if (data['background'] != null) {
            final bg = data['background'];
            _bgColor = _parseColor(bg['color'], fallback: _bgColor);
            final String imgInput = bg['image'] ?? '';
            if (imgInput.isNotEmpty) {
              if (imgInput.startsWith('http')) {
                final cachedPath = resolveCastidoPath('cached_wallpaper.jpg');
                if (File(cachedPath).existsSync()) _bgImageUrl = cachedPath;
                _autoCacheOfflineWallpaper(imgInput);
              } else {
                _bgImageUrl = resolveCastidoPath(imgInput);
              }
            } else {
              _bgImageUrl = '';
            }

            if (bg['gradientColors'] != null && (bg['gradientColors'] as List).isNotEmpty) {
              _gradientColors = (bg['gradientColors'] as List)
                  .map((c) => _parseColor(c, fallback: _bgColor))
                  .toList();
              _gradientDirection = bg['direction'] ?? 'vertical';
            } else {
              _gradientColors = [];
            }
          }

          _overlays = data['overlays'] != null
              ? List<Map<String, dynamic>>.from(data['overlays'])
              : [];

          if (data['logo'] != null) {
            _logoAnchor = data['logo']['anchor'] ?? _logoAnchor;
            _logoTint = data['logo']['tint'] ?? _logoTint;
            double op = (data['logo']['opacity'] as num?)?.toDouble() ?? 0.92;
            _logoOpacity = op.clamp(0.80, 1.0);
          }

          if (data['appsDeck'] != null) {
            final deck = data['appsDeck'];
            _mathCurve = deck['mathCurve'] ?? _mathCurve;
            _formulaX = deck['formulaX']?.toString() ?? '';
            _formulaY = deck['formulaY']?.toString() ?? '';
            _spacing = (deck['spacing'] as num?)?.toDouble() ?? _spacing;
            _focusedScale = (deck['focusedScale'] as num?)?.toDouble() ?? _focusedScale;
            _unfocusedScale = (deck['unfocusedScale'] as num?)?.toDouble() ?? _unfocusedScale;
            _unfocusedOpacity = (deck['unfocusedOpacity'] as num?)?.toDouble() ?? _unfocusedOpacity;
            _cardShape = deck['cardShape'] ?? _cardShape;
            _cardRadius = (deck['cardRadius'] as num?)?.toDouble() ?? _cardRadius;
            if (deck['origin'] != null) {
              _originX = _parsePercent(deck['origin']['x'], 0.5);
              _originY = _parsePercent(deck['origin']['y'], 0.62);
            }
          }

          if (data['apps'] != null) {
            _apps = (data['apps'] as List).map((app) {
              return {
                'name': app['name'] ?? 'App',
                'icon': app['icon'] ?? 'play',
                'color': _parseColor(app['color'], fallback: _accentColor),
                'cmd': app['command'] ?? '',
              };
            }).toList();
          }

          _selectedIndex = 0;
        });

        _notify("Theme '$_themeName' [$_engineMode mode] Active!");
      }
    } catch (e) {
      setState(() => _lastJsonError = e.toString());
      _notify("JSON/Script Error! Triple-Click Logo for Debug Console");
    }
  }

  double _parsePercent(dynamic val, double fallback) {
    if (val == null) return fallback;
    if (val is num) return val.toDouble();
    if (val is String && val.endsWith('%')) {
      return (double.tryParse(val.replaceAll('%', '').trim()) ?? (fallback * 100)) / 100.0;
    }
    return double.tryParse(val.toString()) ?? fallback;
  }

  double _parseCoordinate(dynamic val, double maxDimension) {
    if (val == null) return 0.0;
    if (val is num) return val.toDouble();
    if (val is String && val.endsWith('%')) {
      final p = double.tryParse(val.replaceAll('%', '').trim()) ?? 0.0;
      return (p / 100.0) * maxDimension;
    }
    return double.tryParse(val.toString()) ?? 0.0;
  }

  Color _parseColor(dynamic hex, {Color fallback = const Color(0xFF00E5FF)}) {
    if (hex == null) return fallback;
    try {
      String str = hex.toString().replaceFirst('#', '');
      if (str.length == 6) str = 'FF$str';
      return Color(int.parse('0x$str'));
    } catch (_) {
      return fallback;
    }
  }

  void _safeRunShell(String cmd) {
    if (cmd.trim().isEmpty) return;
    if (!CastidoSecurityGuard.isShellCommandSafe(cmd)) {
      _notify("Blocked Unsafe Shell Command!");
      return;
    }
    Process.start('bash', ['-c', cmd], mode: ProcessStartMode.detached);
  }

  void _handleOverlayAction(Map<String, dynamic> overlay) {
    final action = overlay['action']?.toString().toLowerCase();
    final cmd = overlay['command'] ?? overlay['cmd'];

    if (action == 'prev' || action == 'up' || action == 'left' || action == 'navigate_prev') {
      _rotate(-1);
    } else if (action == 'next' || action == 'down' || action == 'right' || action == 'navigate_next') {
      _rotate(1);
    } else if (action == 'select' || action == 'enter' || action == 'launch') {
      if (_apps.isNotEmpty) _launchApp(_apps[_selectedIndex]);
    } else if (action == 'reload') {
      _loadExternalJsonTheme();
    } else if (action == 'debug') {
      setState(() => _showDebugConsole = !_showDebugConsole);
      if (!_showDebugConsole) _focusNode.requestFocus();
    } else if (action == 'focus_search') {
      _focusNode.requestFocus();
      _notify("Search Active — Type on Keyboard!");
      return;
    } else if (action == 'vol_up' || action == 'vol_down' || action == 'vol_mute') {
      _handleVolumeAction(action!);
      return;
    } else if (action == 'reboot') {
      _safeRunShell('systemctl reboot || reboot');
      _notify("Rebooting Castido OS...");
      return;
    } else if (action == 'power_off') {
      _safeRunShell('systemctl poweroff || poweroff');
      _notify("Shutting Down Castido OS...");
      return;
    } else if (action == 'launch_cmd') {
      if (cmd != null && cmd.toString().trim().isNotEmpty) {
        _safeRunShell(cmd.toString());
        _notify("Launching...");
      } else {
        _notify("No command configured for this item.");
      }
      return;
    }

    if (cmd != null && cmd.toString().trim().isNotEmpty) {
      _safeRunShell(cmd.toString());
      _notify("Executed: $cmd");
    }
  }

  void _updateTime() {
    final now = DateTime.now();
    setState(() {
      _timeString =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";
      _dateString = "${now.day}/${now.month}/${now.year}";
    });
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    _devServer.stop();
    _focusNode.dispose();
    super.dispose();
  }

  void _rotate(int delta) {
    if (_apps.isEmpty) return;
    setState(() {
      _selectedIndex = (_selectedIndex + delta) % _apps.length;
      if (_selectedIndex < 0) _selectedIndex += _apps.length;
    });
  }

  Future<void> _loadWallpaperConfig() async {
    try {
      final cfgFile = File(resolveCastidoPath('wallpaper_config.json'));
      if (await cfgFile.exists()) {
        final cfg = jsonDecode(await cfgFile.readAsString());
        if (mounted) {
          setState(() {
            _manualWallpaperPath = cfg['path']?.toString() ?? '';
            _wallpaperFit = cfg['fit']?.toString() ?? 'cover';
            _wallpaperAlignX = (cfg['alignX'] as num?)?.toDouble() ?? 0.0;
            _wallpaperAlignY = (cfg['alignY'] as num?)?.toDouble() ?? 0.0;
            _wallpaperZoom = (cfg['zoom'] as num?)?.toDouble() ?? 1.0;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveWallpaperConfig() async {
    try {
      final cfgFile = File(resolveCastidoPath('wallpaper_config.json'));
      await cfgFile.writeAsString(jsonEncode({
        'path': _manualWallpaperPath,
        'fit': _wallpaperFit,
        'alignX': _wallpaperAlignX,
        'alignY': _wallpaperAlignY,
        'zoom': _wallpaperZoom,
      }));
    } catch (_) {}
  }

  Widget _buildWallpaperLayer(String activeBgImg) {
    if (activeBgImg.isEmpty) return const SizedBox.shrink();
    final BoxFit fit = _wallpaperFit == 'contain'
        ? BoxFit.contain
        : (_wallpaperFit == 'fill' ? BoxFit.fill : BoxFit.cover);
    final Alignment align = Alignment(_wallpaperAlignX, _wallpaperAlignY);
    Widget imgWidget;
    if (activeBgImg.startsWith('http')) {
      imgWidget = Image.network(
        activeBgImg,
        fit: fit,
        alignment: align,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else if (File(activeBgImg).existsSync()) {
      imgWidget = Image.file(
        File(activeBgImg),
        fit: fit,
        alignment: align,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Positioned.fill(
      child: ClipRect(
        child: Transform.scale(
          scale: _wallpaperZoom,
          alignment: align,
          child: imgWidget,
        ),
      ),
    );
  }

  Future<void> _handleVolumeAction(String action) async {
    String script;
    if (action == 'vol_up') {
      script =
          "cur=\$(pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1 | tr -d '%'); "
          "if [ -n \"\$cur\" ]; then nxt=\$((cur + 5)); [ \"\$nxt\" -gt 120 ] && nxt=120; pactl set-sink-volume @DEFAULT_SINK@ \"\${nxt}%\"; fi; "
          "pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1";
    } else if (action == 'vol_down') {
      script =
          "pactl set-sink-volume @DEFAULT_SINK@ -5% && "
          "pactl get-sink-volume @DEFAULT_SINK@ | grep -oE '[0-9]+%' | head -n1";
    } else {
      script =
          "pactl set-sink-mute @DEFAULT_SINK@ toggle && "
          "pactl get-sink-mute @DEFAULT_SINK@";
    }

    try {
      final res = await Process.run('bash', ['-c', script]);
      final out = res.stdout.toString().trim();
      if (res.exitCode == 0 && out.isNotEmpty) {
        if (out.contains('yes')) {
          _notify("🔇 Audio Muted");
        } else if (out.contains('no')) {
          _notify("🔊 Audio Unmuted");
        } else {
          _notify("🔊 Volume: $out");
        }
      } else {
        CastidoLogger.warn("Audio command failed: ${res.stderr}");
        _notify("Audio device unavailable");
      }
    } catch (e) {
      CastidoLogger.error("Audio error: $e");
    }
  }

  void _notify(String msg) {
    CastidoLogger.info(msg);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF0F172A),
        content: Text(msg, style: TextStyle(color: _accentColor, fontWeight: FontWeight.bold)),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  void _launchApp(Map<String, dynamic> app) {
    final cmd = app['cmd'] as String?;
    if (cmd != null && cmd.isNotEmpty) {
      _safeRunShell(cmd);
    }
    _notify("Launching ${app['name']}...");
  }

  double _evalMathExpr(String expr, Map<String, double> vars) {
    try {
      return _MathExprParser(expr, vars).parse();
    } catch (_) {
      return 0.0;
    }
  }

  Offset _computeItemPosition(int index, Size size) {
    final origin = Offset(size.width * _originX, size.height * _originY);
    final int dist = index - _selectedIndex;

    switch (_mathCurve) {
      case 'custom':
        final vars = <String, double>{
          'dist': dist.toDouble(),
          'index': index.toDouble(),
          'count': _apps.length.toDouble(),
          'spacing': _spacing,
          'pi': math.pi,
        };
        final dx = _formulaX.isNotEmpty ? _evalMathExpr(_formulaX, vars) : dist * _spacing;
        final dy = _formulaY.isNotEmpty ? _evalMathExpr(_formulaY, vars) : 0.0;
        return Offset(origin.dx + dx, origin.dy + dy);
      case 'vertical':
        return Offset(origin.dx, origin.dy + (dist * _spacing));
      case 'circle':
        final angleStep = (2 * math.pi) / _apps.length;
        final currentAngle = dist * angleStep - (math.pi / 2);
        return Offset(
          origin.dx + _spacing * math.cos(currentAngle),
          origin.dy + _spacing * math.sin(currentAngle),
        );
      case 'arc':
        return Offset(
          origin.dx + (dist * _spacing),
          origin.dy + (math.pow(dist.abs(), 1.6) * 18.0),
        );
      case 'horizontal':
      default:
        return Offset(origin.dx + (dist * _spacing), origin.dy);
    }
  }

  Widget _buildGenericOverlay(Map<String, dynamic> overlay, Size size) {
    final String type = overlay['type'] ?? 'text';
    final pos = overlay['position'] ?? {'x': '50%', 'y': '50%'};
    final double posX = _parseCoordinate(pos['x'], size.width);
    final double posY = _parseCoordinate(pos['y'], size.height);
    final String anchor = pos['anchor'] ?? 'center';
    final bool hasAction = overlay['action'] != null || overlay['command'] != null || overlay['cmd'] != null;

    Widget childWidget;

    switch (type) {
      case 'icon':
      case 'icon_button':
        final IconData icon = _getIconData(overlay['icon'] ?? 'search');
        final double iconSize = (overlay['size'] as num?)?.toDouble() ??
            (overlay['fontSize'] as num?)?.toDouble() ?? 26.0;
        final Color iconColor = _parseColor(overlay['color'], fallback: Colors.white);
        final Color? bgColor = overlay['bg'] != null ? _parseColor(overlay['bg']) : null;
        final double radius = (overlay['radius'] as num?)?.toDouble() ?? 10.0;

        childWidget = Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(radius),
            border: hasAction ? Border.all(color: iconColor.withOpacity(0.5), width: 1.5) : null,
          ),
          child: Icon(icon, size: iconSize, color: iconColor),
        );
        break;

      case 'divider':
      case 'line':
        final double w = _parseCoordinate(overlay['width'] ?? '120', size.width);
        final double h = (overlay['height'] as num?)?.toDouble() ?? 3.0;
        final Color col = _parseColor(overlay['color'], fallback: Colors.white70);
        childWidget = Container(width: w, height: h, color: col);
        break;

      case 'image':
        final String src = (overlay['source'] ?? overlay['image'] ?? overlay['url'] ?? '').toString();
        final double w = _parseCoordinate(overlay['width'] ?? '260', size.width);
        final double h = _parseCoordinate(overlay['height'] ?? '150', size.height);
        final double op = ((overlay['opacity'] as num?)?.toDouble() ?? 0.90).clamp(0.0, 1.0);
        final double rad = (overlay['radius'] as num?)?.toDouble() ?? 16.0;
        final String fitStr = (overlay['fit'] ?? 'cover').toString();
        final BoxFit imgFit = fitStr == 'contain'
            ? BoxFit.contain
            : (fitStr == 'fill' ? BoxFit.fill : BoxFit.cover);

        Widget img;
        if (src.startsWith('http')) {
          img = Image.network(src, width: w, height: h, fit: imgFit, errorBuilder: (_, __, ___) => const SizedBox.shrink());
        } else {
          final resolved = resolveCastidoPath(src);
          img = File(resolved).existsSync()
              ? Image.file(File(resolved), width: w, height: h, fit: imgFit, errorBuilder: (_, __, ___) => const SizedBox.shrink())
              : SizedBox(width: w, height: h);
        }
        childWidget = Opacity(
          opacity: op,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(rad),
            child: img,
          ),
        );
        break;

      case 'clock':
        childWidget = Text(
          _timeString,
          style: TextStyle(
            fontSize: (overlay['fontSize'] as num?)?.toDouble() ?? 32.0,
            fontWeight: FontWeight.w800,
            color: _parseColor(overlay['color'], fallback: Colors.white),
            letterSpacing: 1.5,
          ),
        );
        break;

      case 'text':
      default:
        final String txt = overlay['text'] ?? '';
        final double fSize = (overlay['fontSize'] as num?)?.toDouble() ?? 24.0;
        final bool bold = overlay['bold'] ?? false;
        final bool underline = overlay['underline'] ?? false;
        final double spacing = (overlay['letterSpacing'] as num?)?.toDouble() ?? (bold ? 2.5 : 1.2);
        final Color textColor = _parseColor(overlay['color'], fallback: Colors.white);

        childWidget = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              txt,
              style: TextStyle(
                fontSize: fSize,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                color: textColor,
                letterSpacing: spacing,
              ),
            ),
            if (underline) ...[
              const SizedBox(height: 4),
              Container(width: fSize * 2.8, height: 3.5, color: textColor.withOpacity(0.8)),
            ],
          ],
        );
        break;
    }

    final Offset shift = anchor == 'left'
        ? Offset.zero
        : (anchor == 'right' ? const Offset(-1.0, 0.0) : const Offset(-0.5, -0.5));

    return Positioned(
      left: posX,
      top: posY,
      child: FractionalTranslation(
        translation: shift,
        child: MouseRegion(
          cursor: hasAction ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: hasAction ? () => _handleOverlayAction(overlay) : null,
            child: childWidget,
          ),
        ),
      ),
    );
  }

  IconData _getIconData(String? iconName) {
    switch (iconName?.toLowerCase()) {
      case 'arrow_upward':
      case 'arrow_up': return Icons.arrow_upward_rounded;
      case 'arrow_downward':
      case 'arrow_down': return Icons.arrow_downward_rounded;
      case 'arrow_forward':
      case 'arrow_right': return Icons.arrow_forward_rounded;
      case 'arrow_back':
      case 'arrow_left': return Icons.arrow_back_rounded;
      case 'search': return Icons.search_rounded;
      case 'home': return Icons.home_rounded;
      case 'tv': return Icons.tv_rounded;
      case 'robot': return Icons.smart_toy_rounded;
      case 'terminal': return Icons.terminal_rounded;
      case 'movie': return Icons.movie_filter_rounded;
      case 'settings': return Icons.settings_rounded;
      case 'web': return Icons.language_rounded;
      case 'music': return Icons.music_note_rounded;
      case 'volume': return Icons.volume_up_rounded;
      default: return Icons.play_arrow_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final selectedApp = _apps.isNotEmpty ? _apps[_selectedIndex] : null;
    final String activeBgImg = _manualWallpaperPath.isNotEmpty ? _manualWallpaperPath : _bgImageUrl;

    final BoxDecoration backgroundDecoration = BoxDecoration(
      color: _bgColor,
      gradient: (_gradientColors.length >= 2)
          ? LinearGradient(
              begin: _gradientDirection == 'horizontal' ? Alignment.centerLeft : Alignment.topCenter,
              end: _gradientDirection == 'horizontal' ? Alignment.centerRight : Alignment.bottomCenter,
              colors: _gradientColors,
            )
          : null,
    );

    return Scaffold(
      body: Container(
        width: size.width,
        height: size.height,
        decoration: backgroundDecoration,
        child: KeyboardListener(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: (KeyEvent event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) return;

            if (_showDebugConsole) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                setState(() => _showDebugConsole = false);
                _focusNode.requestFocus();
              }
              return;
            }

            final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
            if (focusedWidget is EditableText) {
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                _focusNode.requestFocus();
              }
              return;
            }

            final isCtrl = HardwareKeyboard.instance.isControlPressed;

            if (event is KeyDownEvent) {
              if (event.logicalKey == LogicalKeyboardKey.f12 ||
                  (isCtrl && event.logicalKey == LogicalKeyboardKey.keyD) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyD)) {
                setState(() => _showDebugConsole = true);
                return;
              }
              if ((isCtrl && event.logicalKey == LogicalKeyboardKey.keyR) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyR)) {
                _loadExternalJsonTheme();
                return;
              }
              if (event.logicalKey == LogicalKeyboardKey.f11 ||
                  (isCtrl && event.logicalKey == LogicalKeyboardKey.keyL) ||
                  (_engineMode == 'canvas' && event.logicalKey == LogicalKeyboardKey.keyL)) {
                setState(() => _showLiveLogs = !_showLiveLogs);
                return;
              }
            }

            if (_engineMode == 'eval') {
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                setState(() => _evalSearchQuery = '');
              } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
                if (_evalSearchQuery.isNotEmpty) {
                  setState(() => _evalSearchQuery = _evalSearchQuery.substring(0, _evalSearchQuery.length - 1));
                }
              } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                setState(() => _evalSelectedIndex = (_evalSelectedIndex - 1).clamp(0, 99));
              } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                setState(() => _evalSelectedIndex = (_evalSelectedIndex + 1).clamp(0, 99));
              } else if (!isCtrl &&
                  !HardwareKeyboard.instance.isAltPressed &&
                  event.character != null &&
                  event.character!.isNotEmpty &&
                  event.character!.codeUnitAt(0) >= 32) {
                setState(() => _evalSearchQuery += event.character!);
              }
              return;
            }

            if (_engineMode == 'canvas') {
              if (_mathCurve == 'vertical') {
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) _rotate(1);
              } else {
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) _rotate(1);
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.select)) {
                if (selectedApp != null) _launchApp(selectedApp);
              }
            }
          },
          child: Stack(
            children: [
              // Background Wallpaper Layer (Supports Adjust / Crop / Zoom)
              if (activeBgImg.isNotEmpty) _buildWallpaperLayer(activeBgImg),

              // MODE A: Full flutter_eval Script Sandbox Canvas
              if (_engineMode == 'eval')
                Positioned.fill(
                  child: CastidoEvalCanvas(
                    scriptCode: _evalScript,
                    accentColor: _accentColor,
                    searchQuery: _evalSearchQuery,
                    selectedIndex: _evalSelectedIndex,
                    onSearchChanged: (q) => setState(() => _evalSearchQuery = q),
                    onSelectedIndexChanged: (idx) => setState(() => _evalSelectedIndex = idx),
                    onBridgeTrigger: (action, payload) {
                      _handleOverlayAction({'action': action, 'command': payload});
                    },
                    onEvalError: (err) {
                      setState(() => _lastJsonError = err);
                    },
                  ),
                ),

              // MODE B: Native Fast Declarative Canvas
              if (_engineMode == 'canvas') ...[
                ..._overlays.map((ov) => _buildGenericOverlay(ov, size)),
                if (_apps.isNotEmpty)
                  ...List.generate(_apps.length, (index) {
                    final isSelected = index == _selectedIndex;
                    final pos = _computeItemPosition(index, size);
                    final double scale = isSelected ? _focusedScale : _unfocusedScale;
                    final double opacity = isSelected ? 1.0 : _unfocusedOpacity;
                    final double baseSize = 58.0;
                    final double currentSize = baseSize * scale;

                    return AnimatedPositioned(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      left: pos.dx - (currentSize / 2),
                      top: pos.dy - (currentSize / 2),
                      child: Opacity(
                        opacity: opacity.clamp(0.0, 1.0),
                        child: GestureDetector(
                          onTap: () {
                            if (isSelected) {
                              _launchApp(_apps[index]);
                            } else {
                              setState(() => _selectedIndex = index);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: currentSize,
                            height: currentSize,
                            decoration: BoxDecoration(
                              shape: _cardShape == 'circle' ? BoxShape.circle : BoxShape.rectangle,
                              borderRadius: _cardShape == 'circle' ? null : BorderRadius.circular(_cardRadius),
                              color: _apps[index]['color'],
                              border: Border.all(
                                color: isSelected ? Colors.white : Colors.transparent,
                                width: isSelected ? 3.0 : 0.0,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: _apps[index]['color'].withOpacity(0.85),
                                        blurRadius: 30,
                                        spreadRadius: 5,
                                      )
                                    ]
                                  : [],
                            ),
                            child: Center(
                              child: Icon(
                                _getIconData(_apps[index]['icon']),
                                size: currentSize * 0.52,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                if (selectedApp != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: (size.height * _originY) + 52,
                    child: Center(
                      child: Text(
                        selectedApp['name'],
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],

              // Protected AS-INVENTIONS Vault HUD (with soft invisible corner vignette)
              _buildLogoVignette(),
              _buildProtectedLogoHud(size),

              // Default-Hidden Live Log Box Overlay
              if (_showLiveLogs && !_showDebugConsole)
                CastidoLiveLogOverlay(
                  accentColor: _accentColor,
                  onClose: () => setState(() => _showLiveLogs = false),
                ),

              // Hidden Developer Console Overlay
              if (_showDebugConsole)
                CastidoDebugConsole(
                  serverIp: _devServer.localIp,
                  serverPort: _devServer.port,
                  currentThemeName: _themeName,
                  lastError: _lastJsonError,
                  accentColor: _accentColor,
                  activeWallpaperPath: activeBgImg,
                  wallpaperFit: _wallpaperFit,
                  wallpaperAlignX: _wallpaperAlignX,
                  wallpaperAlignY: _wallpaperAlignY,
                  wallpaperZoom: _wallpaperZoom,
                  showLiveLogs: _showLiveLogs,
                  onClose: () {
                    setState(() => _showDebugConsole = false);
                    _focusNode.requestFocus();
                  },
                  onReload: () => _loadExternalJsonTheme(),
                  onSelectPreset: (file) async {
                    final f = File(resolveCastidoPath('themes/$file'));
                    if (await f.exists()) {
                      await File(resolveCastidoPath('theme.json')).writeAsString(await f.readAsString());
                      setState(() => _manualWallpaperPath = '');
                      await _saveWallpaperConfig();
                      await _loadExternalJsonTheme();
                      setState(() => _showDebugConsole = false);
                      _focusNode.requestFocus();
                    }
                  },
                  onSetWallpaperUrl: (url) => _applyWallpaperFromInput(url),
                  onUpdateWallpaperAdjust: (fit, ax, ay, zoom) async {
                    setState(() {
                      _wallpaperFit = fit;
                      _wallpaperAlignX = ax;
                      _wallpaperAlignY = ay;
                      _wallpaperZoom = zoom;
                    });
                    await _saveWallpaperConfig();
                    _notify("Wallpaper Position Saved!");
                  },
                  onClearWallpaper: () async {
                    setState(() {
                      _manualWallpaperPath = '';
                      _bgImageUrl = '';
                      _wallpaperFit = 'cover';
                      _wallpaperAlignX = 0.0;
                      _wallpaperAlignY = 0.0;
                      _wallpaperZoom = 1.0;
                    });
                    await _saveWallpaperConfig();
                    final wpFile = File(resolveCastidoPath('cached_wallpaper.jpg'));
                    if (wpFile.existsSync()) {
                      wpFile.deleteSync();
                    }
                    _notify("Wallpaper Cleared!");
                  },
                  onSystemAction: (act) => _handleOverlayAction({'action': act}),
                  onToggleLiveLogs: () => setState(() {
                    _showDebugConsole = false;
                    _showLiveLogs = true;
                  }),
                  onRunSystemTool: (cmd) {
                    _safeRunShell(cmd);
                    _notify("Opening Tool...");
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLogoVignette() {
    if (_logoAnchor == 'center') {
      return Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Container(
            height: 150,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withOpacity(0.42), Colors.transparent],
              ),
            ),
          ),
        ),
      );
    }

    double? left, right, top, bottom;
    Alignment centerAlign;
    switch (_logoAnchor) {
      case 'top-right':
        right = 0; top = 0; centerAlign = Alignment.topRight; break;
      case 'bottom-left':
        left = 0; bottom = 0; centerAlign = Alignment.bottomLeft; break;
      case 'bottom-right':
        right = 0; bottom = 0; centerAlign = Alignment.bottomRight; break;
      case 'top-left':
      default:
        left = 0; top = 0; centerAlign = Alignment.topLeft; break;
    }

    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: IgnorePointer(
        child: Container(
          width: 300,
          height: 300,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: centerAlign,
              radius: 0.90,
              colors: [
                Colors.black.withOpacity(0.42),
                Colors.black.withOpacity(0.16),
                Colors.transparent,
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProtectedLogoHud(Size size) {
    double? left, right, top, bottom;

    switch (_logoAnchor) {
      case 'top-right': right = 45; top = 30; break;
      case 'center': left = size.width / 2 - 40; top = 40; break;
      case 'bottom-left': left = 45; bottom = 35; break;
      case 'bottom-right': right = 45; bottom = 35; break;
      case 'top-left':
      default: left = 45; top = 30; break;
    }

    Widget logoImage = Image.asset(
      'assets/images/logo.png',
      width: 40,
      height: 40,
      fit: BoxFit.contain,
      errorBuilder: (c, e, s) => const Icon(Icons.bolt_rounded, color: Colors.cyanAccent),
    );

    // Silent Contrast Guard: blends naturally without distracting boxes/glows,
    // but nudges color away if a theme tries to hide the logo against the same bg color.
    final Color refBg = _gradientColors.isNotEmpty ? _gradientColors.first : _bgColor;
    final bool bgIsBright = refBg.computeLuminance() > 0.52;
    final double colorDiff =
        ((_accentColor.red - refBg.red).abs() +
         (_accentColor.green - refBg.green).abs() +
         (_accentColor.blue - refBg.blue).abs()) / 765.0;

    final Color safeAccent = colorDiff < 0.22
        ? (bgIsBright ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0))
        : _accentColor;
    const Color safeTitleColor = Colors.white;
    final List<Shadow> softShadow = [
      Shadow(
        color: Colors.black.withOpacity(0.55),
        blurRadius: 10,
        offset: const Offset(0, 1),
      ),
    ];

    if (_logoTint == 'auto') {
      logoImage = ColorFiltered(
        colorFilter: ColorFilter.mode(
          colorDiff < 0.22 ? Colors.white : _accentColor,
          colorDiff < 0.22 ? BlendMode.srcIn : BlendMode.modulate,
        ),
        child: logoImage,
      );
    }

    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: GestureDetector(
        onTap: () {
          final now = DateTime.now();
          if (now.difference(_lastLogoTap).inMilliseconds < 1200) {
            _logoTapCount++;
          } else {
            _logoTapCount = 1;
          }
          _lastLogoTap = now;
          if (_logoTapCount >= 3) {
            _logoTapCount = 0;
            setState(() => _showDebugConsole = !_showDebugConsole);
          }
        },
        child: Opacity(
          opacity: _logoOpacity.clamp(0.80, 1.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              logoImage,
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'CASTIDO',
                        style: TextStyle(
                          color: safeTitleColor,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.5,
                          fontSize: 18,
                          shadows: softShadow,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '2.0',
                        style: TextStyle(
                          color: safeAccent,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          shadows: softShadow,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'BY AS-INVENTIONS',
                    style: TextStyle(
                      color: safeAccent.withOpacity(0.85),
                      letterSpacing: 1.8,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      shadows: softShadow,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MathExprParser {
  final String _s;
  final Map<String, double> _vars;
  int _pos = 0;

  _MathExprParser(this._s, this._vars);

  double parse() => _parseExpr();

  void _skipWs() {
    while (_pos < _s.length && _s[_pos].trim().isEmpty) {
      _pos++;
    }
  }

  double _parseExpr() {
    double left = _parseTerm();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '+') {
        _pos++;
        left += _parseTerm();
      } else if (_pos < _s.length && _s[_pos] == '-') {
        _pos++;
        left -= _parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  double _parseTerm() {
    double left = _parseFactor();
    while (true) {
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '*') {
        _pos++;
        left *= _parseFactor();
      } else if (_pos < _s.length && _s[_pos] == '/') {
        _pos++;
        final right = _parseFactor();
        left = right == 0 ? 0.0 : left / right;
      } else {
        break;
      }
    }
    return left;
  }

  double _parseFactor() {
    _skipWs();
    if (_pos < _s.length && _s[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }
    if (_pos < _s.length && _s[_pos] == '(') {
      _pos++;
      final val = _parseExpr();
      _skipWs();
      if (_pos < _s.length && _s[_pos] == ')') _pos++;
      return val;
    }
    if (_pos < _s.length && RegExp(r'[a-zA-Z_]').hasMatch(_s[_pos])) {
      final start = _pos;
      while (_pos < _s.length && RegExp(r'[a-zA-Z0-9_]').hasMatch(_s[_pos])) {
        _pos++;
      }
      final ident = _s.substring(start, _pos);
      _skipWs();
      if (_pos < _s.length && _s[_pos] == '(') {
        _pos++;
        final arg = _parseExpr();
        _skipWs();
        if (_pos < _s.length && _s[_pos] == ')') _pos++;
        switch (ident) {
          case 'sin': return math.sin(arg);
          case 'cos': return math.cos(arg);
          case 'tan': return math.tan(arg);
          case 'sqrt': return arg >= 0 ? math.sqrt(arg) : 0.0;
          case 'abs': return arg.abs();
          default: return 0.0;
        }
      }
      return _vars[ident] ?? 0.0;
    }
    final start = _pos;
    while (_pos < _s.length && RegExp(r'[0-9.]').hasMatch(_s[_pos])) {
      _pos++;
    }
    if (start == _pos) return 0.0;
    return double.tryParse(_s.substring(start, _pos)) ?? 0.0;
  }
}
