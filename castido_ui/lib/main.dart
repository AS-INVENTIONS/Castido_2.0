
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const CastidoOSApp());
}

// --- 1. RECURSIVE ZERO-DEPENDENCY MATH PARSER ---
class CastidoMathEngine {
  final String input;
  final Map<String, double> vars;
  int _pos = 0;

  CastidoMathEngine(this.input, this.vars);

  static double evaluate(String expression, Map<String, double> variables) {
    if (expression.trim().isEmpty) return 0.0;
    try {
      final clean = expression.replaceAll(' ', '').toLowerCase();
      final engine = CastidoMathEngine(clean, variables);
      return engine._parseExpression();
    } catch (_) {
      return 0.0;
    }
  }

  double _parseExpression() {
    double v = _parseTerm();
    while (_pos < input.length) {
      final op = input[_pos];
      if (op == '+') { _pos++; v += _parseTerm(); }
      else if (op == '-') { _pos++; v -= _parseTerm(); }
      else break;
    }
    return v;
  }

  double _parseTerm() {
    double v = _parseFactor();
    while (_pos < input.length) {
      final op = input[_pos];
      if (op == '*') { _pos++; v *= _parseFactor(); }
      else if (op == '/') {
        final d = _parseFactor();
        v = (d != 0 ? v / d : 0.0);
      } else break;
    }
    return v;
  }

  double _parseFactor() {
    if (_pos >= input.length) return 0.0;
    if (input[_pos] == '-') { _pos++; return -_parseFactor(); }
    if (input[_pos] == '+') { _pos++; return _parseFactor(); }

    if (input[_pos] == '(') {
      _pos++;
      final v = _parseExpression();
      if (_pos < input.length && input[_pos] == ')') _pos++;
      return v;
    }

    final start = _pos;
    while (_pos < input.length && RegExp(r'[a-z_]').hasMatch(input[_pos])) {
      _pos++;
    }
    if (_pos > start) {
      final name = input.substring(start, _pos);
      if (_pos < input.length && input[_pos] == '(') {
        _pos++;
        final arg = _parseExpression();
        if (_pos < input.length && input[_pos] == ')') _pos++;
        switch (name) {
          case 'sin': return math.sin(arg);
          case 'cos': return math.cos(arg);
          case 'abs': return arg.abs();
          case 'sqrt': return (arg >= 0 ? math.sqrt(arg) : 0.0);
        }
      }
      return vars[name] ?? 0.0;
    }

    final numStart = _pos;
    while (_pos < input.length && RegExp(r'[0-9.]').hasMatch(input[_pos])) {
      _pos++;
    }
    return double.tryParse(input.substring(numStart, _pos)) ?? 0.0;
  }
}

// --- 2. MAIN APP ---
class CastidoOSApp extends StatelessWidget {
  const CastidoOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Castido 2.0 - Universal Canvas Engine',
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
  String _timeString = '';
  String _dateString = '';

  // Theme State
  String _themeName = "Default Canvas";
  Color _accentColor = const Color(0xFF00E5FF);

  // Primitive 1: Background
  Color _bgColor = const Color(0xFF030508);
  List<Color> _gradientColors = [];
  String _bgImageUrl = "";
  String _gradientDirection = "horizontal";

  // Primitive 2: Overlays (Generic Text, Shapes, Buttons)
  List<Map<String, dynamic>> _overlays = [];

  // Primitive 3: Parametric Apps Deck
  String _mathCurve = "horizontal";
  String _formulaX = "";
  String _formulaY = "";
  double _originX = 0.5;
  double _originY = 0.75;
  double _spacing = 110.0;
  double _focusedScale = 1.25;
  double _unfocusedScale = 0.90;
  double _unfocusedOpacity = 0.85;
  String _cardShape = "rounded"; // rounded, circle, flat_icon
  double _cardRadius = 14.0;
  List<Map<String, dynamic>> _apps = [];

  // Primitive 4: Protected AS-INVENTIONS Vault
  String _logoAnchor = "top-left";
  double _logoOpacity = 0.90;
  String _logoTint = "auto";

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadFallbackDefaults();
    _loadExternalJsonTheme();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _updateTime());
  }

  void _loadFallbackDefaults() {
    _apps = [
      {'name': 'Home', 'icon': 'settings', 'color': const Color(0xFF0284C7), 'cmd': ''},
      {'name': 'Search', 'icon': 'web', 'color': const Color(0xFFEAB308), 'cmd': ''},
      {'name': 'YouTube', 'icon': 'play', 'color': const Color(0xFFEF4444), 'cmd': 'chromium --kiosk https://youtube.com/tv'},
      {'name': 'Live TV', 'icon': 'tv', 'color': const Color(0xFFEA580C), 'cmd': 'waydroid app launch com.jio.jioplay.tv'},
      {'name': 'Music', 'icon': 'music', 'color': const Color(0xFF7C3AED), 'cmd': 'mpv'},
    ];
  }

  Future<void> _loadExternalJsonTheme() async {
    try {
      final file = File('theme.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final dynamic data = jsonDecode(content);

        setState(() {
          _themeName = data['themeName'] ?? _themeName;
          _accentColor = _parseColor(data['accentColor'], fallback: _accentColor);

          // 1. Background Primitive
          if (data['background'] != null) {
            final bg = data['background'];
            _bgColor = _parseColor(bg['color'], fallback: _bgColor);
            _bgImageUrl = bg['image'] ?? '';
            if (bg['gradientColors'] != null && (bg['gradientColors'] as List).isNotEmpty) {
              _gradientColors = (bg['gradientColors'] as List)
                  .map((c) => _parseColor(c, fallback: _bgColor))
                  .toList();
              _gradientDirection = bg['direction'] ?? 'horizontal';
            } else {
              _gradientColors = [];
            }
          }

          // 2. Generic Overlays Primitive
          if (data['overlays'] != null) {
            _overlays = List<Map<String, dynamic>>.from(data['overlays']);
          } else {
            _overlays = [];
          }

          // 3. Protected Logo HUD
          if (data['logo'] != null) {
            _logoAnchor = data['logo']['anchor'] ?? _logoAnchor;
            _logoTint = data['logo']['tint'] ?? _logoTint;
            double op = (data['logo']['opacity'] as num?)?.toDouble() ?? 0.90;
            _logoOpacity = op.clamp(0.20, 1.0);
          }

          // 4. Parametric Apps Deck
          if (data['appsDeck'] != null) {
            final deck = data['appsDeck'];
            _mathCurve = deck['mathCurve'] ?? _mathCurve;
            _spacing = (deck['spacing'] as num?)?.toDouble() ?? _spacing;
            _focusedScale = (deck['focusedScale'] as num?)?.toDouble() ?? _focusedScale;
            _unfocusedScale = (deck['unfocusedScale'] as num?)?.toDouble() ?? _unfocusedScale;
            _unfocusedOpacity = (deck['unfocusedOpacity'] as num?)?.toDouble() ?? _unfocusedOpacity;
            _cardShape = deck['cardShape'] ?? _cardShape;
            _cardRadius = (deck['cardRadius'] as num?)?.toDouble() ?? _cardRadius;
            _formulaX = deck['formulaX'] ?? '';
            _formulaY = deck['formulaY'] ?? '';

            if (deck['origin'] != null) {
              _originX = _parsePercent(deck['origin']['x'], 0.5);
              _originY = _parsePercent(deck['origin']['y'], 0.75);
            }
          }

          // Apps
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

        _notify("Theme '$_themeName' Applied to Canvas!");
      }
    } catch (e) {
      _notify("JSON Safe Fallback Activated");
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

  
  // Auto-Save Wallpaper to Disk for 100% Offline Boot
  Future<void> _autoCacheOfflineWallpaper(String url) async {
    try {
      final request = await HttpClient().getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode == 200) {
        final bytes = await response.fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        final file = File('cached_wallpaper.jpg');
        await file.writeAsBytes(bytes);
        if (mounted) {
          setState(() {
            _bgImageUrl = 'cached_wallpaper.jpg';
          });
        }
      }
    } catch (_) {
      // Offline fallback: keep existing cached file if available
    }
  }

  
  // Universal Overlay Action & Command Dispatcher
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
    }

    if (cmd != null && cmd.toString().isNotEmpty) {
      Process.run('bash', ['-c', cmd.toString()]);
      _notify("Action: $cmd");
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

  void _notify(String msg) {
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
      Process.run('bash', ['-c', cmd]);
    }
    _notify("Launching ${app['name']}...");
  }

  // Parametric Math Calculator
  Offset _computeItemPosition(int index, Size size) {
    final origin = Offset(size.width * _originX, size.height * _originY);
    final int dist = index - _selectedIndex;

    switch (_mathCurve) {
      case 'custom':
        final mathVars = {
          'dist': dist.toDouble(),
          'spacing': _spacing,
          'w': size.width,
          'h': size.height,
        };
        final customX = CastidoMathEngine.evaluate(_formulaX, mathVars);
        final customY = CastidoMathEngine.evaluate(_formulaY, mathVars);
        return Offset(origin.dx + customX, origin.dy + customY);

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

  // --- GENERIC OVERLAYS BUILDER (The Anti-Curve-Fitting Engine!) ---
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

    // Background decoration
    DecorationImage? bgImageDeco;
    if (_bgImageUrl.isNotEmpty) {
      if (File('cached_wallpaper.jpg').existsSync()) {
        bgImageDeco = DecorationImage(image: FileImage(File('cached_wallpaper.jpg')), fit: BoxFit.cover);
      } else if (_bgImageUrl.startsWith('http')) {
        bgImageDeco = DecorationImage(image: NetworkImage(_bgImageUrl), fit: BoxFit.cover);
      } else {
        bgImageDeco = DecorationImage(image: FileImage(File(_bgImageUrl)), fit: BoxFit.cover);
      }
    }

    BoxDecoration backgroundDecoration = BoxDecoration(
      color: _bgColor,
      image: bgImageDeco,
      gradient: _gradientColors.length >= 2
          ? LinearGradient(
              begin: _gradientDirection == 'vertical' ? Alignment.topCenter : Alignment.centerLeft,
              end: _gradientDirection == 'vertical' ? Alignment.bottomCenter : Alignment.centerRight,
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
            if (event is KeyDownEvent) {
              if (_mathCurve == 'vertical') {
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowDown) _rotate(1);
              } else {
                if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _rotate(-1);
                if (event.logicalKey == LogicalKeyboardKey.arrowRight) _rotate(1);
              }
              if (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.select) {
                if (selectedApp != null) _launchApp(selectedApp);
              } else if (event.logicalKey == LogicalKeyboardKey.keyR) {
                _loadExternalJsonTheme();
              }
            }
          },
          child: Stack(
            children: [
              // 1. Generic Overlays (Text, Lines, Custom Buttons)
              ..._overlays.map((ov) => _buildGenericOverlay(ov, size)),

              // 2. Parametric Apps Deck
              if (_apps.isNotEmpty)
                ...List.generate(_apps.length, (index) {
                  final isSelected = index == _selectedIndex;
                  final pos = _computeItemPosition(index, size);
                  final double scale = isSelected ? _focusedScale : _unfocusedScale;
                  final double opacity = isSelected ? 1.0 : _unfocusedOpacity;
                  final double baseSize = 56.0;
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
                            setState(() { _selectedIndex = index; });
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
                                      color: _apps[index]['color'].withOpacity(0.8),
                                      blurRadius: 28,
                                      spreadRadius: 4,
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

              // 3. Selected App Label Floating under deck
              if (selectedApp != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: (size.height * _originY) + 48,
                  child: Center(
                    child: Text(
                      selectedApp['name'],
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),

              // 4. Protected AS-INVENTIONS Vault HUD (Topmost Layer)
              _buildProtectedLogoHud(size),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProtectedLogoHud(Size size) {
    double? left, right, top, bottom;

    switch (_logoAnchor) {
      case 'top-right':
        right = 45; top = 30; break;
      case 'center':
        left = size.width / 2 - 40; top = 40; break;
      case 'bottom-left':
        left = 45; bottom = 35; break;
      case 'bottom-right':
        right = 45; bottom = 35; break;
      case 'top-left':
      default:
        left = 45; top = 30; break;
    }

    Widget logoImage = Image.asset(
      'assets/images/logo.png',
      width: 40,
      height: 40,
      fit: BoxFit.contain,
      errorBuilder: (c, e, s) => const Icon(Icons.bolt_rounded, color: Colors.cyanAccent),
    );

    if (_logoTint == 'auto') {
      logoImage = ColorFiltered(
        colorFilter: ColorFilter.mode(_accentColor, BlendMode.modulate),
        child: logoImage,
      );
    }

    return Positioned(
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      child: Opacity(
        opacity: _logoOpacity,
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
                    const Text(
                      'CASTIDO',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.5,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: _accentColor.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '2.0',
                        style: TextStyle(color: _accentColor, fontWeight: FontWeight.bold, fontSize: 10),
                      ),
                    ),
                  ],
                ),
                Text(
                  'BY AS-INVENTIONS',
                  style: TextStyle(
                    color: _accentColor.withOpacity(0.8),
                    letterSpacing: 1.8,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

