
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';


// --- CASTIDO 2.0 ZERO-DEPENDENCY RECURSIVE MATH PARSER ---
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
        _pos++;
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

void main() {
  runApp(const CastidoOSApp());
}

class CastidoOSApp extends StatelessWidget {
  const CastidoOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Castido 2.0 - Universal OS Shell',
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

  // Theme Model Data
  String _themeName = "Universal Hybrid";
  Color _backgroundColor = const Color(0xFF030508);
  Color _accentColor = const Color(0xFF00E5FF);

  // Layer 1: Dynamic Hero Canvas
  bool _heroEnabled = true;
  String _heroMode = "selected_app_expand";
  double _heroOpacity = 0.35;

  // Layer 2: Parametric Apps Deck
  String _mathCurve = "horizontal"; // horizontal, vertical, circle, arc
  double _originX = 0.5;
  double _originY = 0.62;
  double _spacing = 135.0;
  double _focusedScale = 1.45;
  double _unfocusedScale = 0.85;
  double _unfocusedOpacity = 0.45;
  String _cardShape = "rounded";
  String _formulaX = "";
  String _formulaY = ""; // circle, rounded, flat_icon
  double _cardRadius = 20.0;
  List<Map<String, dynamic>> _apps = [];

  // Layer 3: Modular Widgets
  Map<String, dynamic> _clockConfig = {
    'enabled': true,
    'x': '82%',
    'y': '5%',
    'fontSize': 34.0,
  };

  // Layer 4: Protected AS-INVENTIONS Vault HUD
  String _logoAnchor = "top-left";
  double _logoOpacity = 0.95;
  String _logoTint = "auto"; // auto (matches accentColor) or original

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadDefaultFallback();
    _loadExternalJsonTheme();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _updateTime());
  }

  void _loadDefaultFallback() {
    _apps = [
      {'name': 'YouTube', 'icon': 'play', 'color': const Color(0xFFFF334B), 'cmd': 'chromium --kiosk https://youtube.com/tv'},
      {'name': 'JioTV (Live)', 'icon': 'tv', 'color': const Color(0xFF0091FF), 'cmd': 'waydroid app launch com.jio.jioplay.tv'},
      {'name': 'XINO Brain', 'icon': 'robot', 'color': const Color(0xFF00F5D4), 'cmd': 'echo XINO'},
      {'name': 'Terminal', 'icon': 'terminal', 'color': const Color(0xFF38EF7D), 'cmd': 'x-terminal-emulator'},
      {'name': 'Media Player', 'icon': 'movie', 'color': const Color(0xFFB5179E), 'cmd': 'mpv'},
      {'name': 'Settings', 'icon': 'settings', 'color': const Color(0xFFFFB703), 'cmd': ''},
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
          _backgroundColor = _parseColor(data['backgroundColor'], fallback: _backgroundColor);
          _accentColor = _parseColor(data['accentColor'], fallback: _accentColor);

          // Hero Canvas
          if (data['heroCanvas'] != null) {
            _heroEnabled = data['heroCanvas']['enabled'] ?? true;
            _heroMode = data['heroCanvas']['mode'] ?? _heroMode;
            _heroOpacity = (data['heroCanvas']['opacity'] as num?)?.toDouble() ?? 0.35;
          }

          // Protected Logo HUD
          _logoAnchor = data['logoAnchor'] ?? _logoAnchor;
          _logoTint = data['logoTint'] ?? _logoTint;
          double userLogoOp = (data['logoOpacity'] as num?)?.toDouble() ?? 0.95;
          _logoOpacity = userLogoOp.clamp(0.20, 1.0); // Enforce min 20% opacity

          // Clock Config
          if (data['clock'] != null) {
            _clockConfig = data['clock'];
          }

          // Parametric Apps Deck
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
              _originY = _parsePercent(deck['origin']['y'], 0.62);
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

        _notify("Theme '$_themeName' Loaded via Universal Engine!");
      }
    } catch (e) {
      _notify("JSON Error: Using Safe Fallback");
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

  // Universal Icon Renderer (Supports File Path OR Material Keywords)
  Widget _buildIconWidget(dynamic iconVal, Color color, double size) {
    if (iconVal is String) {
      // Check if it is a local image file or asset path
      if (iconVal.endsWith('.png') || iconVal.endsWith('.jpg') || iconVal.startsWith('/')) {
        return Image.file(
          File(iconVal),
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (c, e, s) => Icon(Icons.apps_rounded, color: color, size: size),
        );
      }
      // Material Icon keywords
      IconData iconData;
      switch (iconVal.toLowerCase()) {
        case 'tv': iconData = Icons.tv_rounded; break;
        case 'robot': iconData = Icons.smart_toy_rounded; break;
        case 'terminal': iconData = Icons.terminal_rounded; break;
        case 'movie': iconData = Icons.movie_filter_rounded; break;
        case 'settings': iconData = Icons.settings_rounded; break;
        case 'web': iconData = Icons.language_rounded; break;
        case 'music': iconData = Icons.music_note_rounded; break;
        case 'game': iconData = Icons.sports_esports_rounded; break;
        default: iconData = Icons.play_arrow_rounded; break;
      }
      return Icon(iconData, size: size, color: color);
    }
    return Icon(Icons.play_arrow_rounded, size: size, color: color);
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

  // Parametric Curve Positioning Math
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

      case 'horizontal':
        return Offset(origin.dx + (dist * _spacing), origin.dy);

      case 'vertical':
        return Offset(origin.dx, origin.dy + (dist * _spacing));

      case 'arc':
        return Offset(
          origin.dx + (dist * _spacing),
          origin.dy + (math.pow(dist.abs(), 1.6) * 20.0),
        );

      case 'circle':
      default:
        final angleStep = (2 * math.pi) / _apps.length;
        final currentAngle = dist * angleStep - (math.pi / 2);
        return Offset(
          origin.dx + _spacing * math.cos(currentAngle),
          origin.dy + _spacing * math.sin(currentAngle),
        );
    }
  }

  // Dynamic Card Shape Generator
  BoxDecoration _buildCardDecoration(bool isSelected, Color appColor) {
    if (_cardShape == 'flat_icon') {
      return BoxDecoration(
        color: Colors.transparent,
        boxShadow: isSelected
            ? [
                BoxShadow(
                  color: appColor.withOpacity(0.85),
                  blurRadius: 36,
                  spreadRadius: 6,
                )
              ]
            : [],
      );
    }

    BorderRadius? radius;
    BoxShape shape = BoxShape.rectangle;

    if (_cardShape == 'circle') {
      shape = BoxShape.circle;
    } else {
      radius = BorderRadius.circular(_cardRadius);
    }

    return BoxDecoration(
      shape: shape,
      borderRadius: radius,
      color: isSelected ? appColor.withOpacity(0.28) : const Color(0xFF0F1420),
      border: Border.all(
        color: isSelected ? appColor : Colors.white24,
        width: isSelected ? 3.0 : 1.2,
      ),
      boxShadow: isSelected
          ? [
              BoxShadow(
                color: appColor.withOpacity(0.7),
                blurRadius: 32,
                spreadRadius: 4,
              )
            ]
          : [],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final selectedApp = _apps.isNotEmpty ? _apps[_selectedIndex] : null;
    final Color selectedColor = selectedApp != null ? selectedApp['color'] : _accentColor;

    return Scaffold(
      backgroundColor: _backgroundColor,
      body: KeyboardListener(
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
            // Layer 1: Dynamic Hero Canvas (Selected App Cinematic Expansion)
            if (_heroEnabled && selectedApp != null)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 400),
                top: _heroMode == 'selected_app_expand' ? size.height * 0.12 : -100,
                left: size.width / 2 - 320,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  width: 640,
                  height: 480,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: selectedColor.withOpacity(_heroOpacity),
                        blurRadius: 140,
                        spreadRadius: 50,
                      ),
                    ],
                  ),
                ),
              ),

            // Layer 2: Parametric Apps Deck
            if (_apps.isNotEmpty)
              ...List.generate(_apps.length, (index) {
                final isSelected = index == _selectedIndex;
                final pos = _computeItemPosition(index, size);
                final double scale = isSelected ? _focusedScale : _unfocusedScale;
                final double opacity = isSelected ? 1.0 : _unfocusedOpacity;
                final double baseSize = 64.0;
                final double currentSize = baseSize * scale;

                return AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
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
                          setState(() {
                            _selectedIndex = index;
                          });
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: currentSize,
                        height: currentSize,
                        decoration: _buildCardDecoration(isSelected, _apps[index]['color']),
                        child: Center(
                          child: _buildIconWidget(
                            _apps[index]['icon'],
                            isSelected ? _apps[index]['color'] : Colors.white70,
                            currentSize * 0.48,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),

            // Selected App Label
            if (selectedApp != null)
              Positioned(
                left: 0,
                right: 0,
                top: (size.height * _originY) + (_mathCurve == 'circle' ? -35 : 70),
                child: Column(
                  children: [
                    Text(
                      selectedApp['name'],
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: selectedColor,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Press ENTER to Launch',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // Layer 3: Modular Widgets (Clock)
            if (_clockConfig['enabled'] == true)
              Positioned(
                left: _clockConfig['x'] != null ? _parseCoordinate(_clockConfig['x'], size.width) : null,
                right: _clockConfig['right'] != null ? _parseCoordinate(_clockConfig['right'], size.width) : (_clockConfig['x'] == null ? 50 : null),
                top: _parseCoordinate(_clockConfig['y'] ?? '5%', size.height),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _timeString,
                      style: TextStyle(
                        fontSize: (_clockConfig['fontSize'] as num?)?.toDouble() ?? 34.0,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: 1.5,
                      ),
                    ),
                    Text(
                      _dateString,
                      style: const TextStyle(fontSize: 13, color: Colors.white54),
                    ),
                  ],
                ),
              ),

            // Layer 4: Protected AS-INVENTIONS Vault HUD (Adaptive Logo Tint)
            _buildProtectedLogoHud(size),

            // Bottom Navigation Hint
            Positioned(
              bottom: 20,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _mathCurve == 'vertical' ? Icons.arrow_upward_rounded : Icons.arrow_back_rounded,
                    size: 14,
                    color: _accentColor,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _mathCurve == 'vertical' ? 'UP / DOWN to Scroll' : 'LEFT / RIGHT to Navigate',
                    style: const TextStyle(color: Colors.white54, fontSize: 12, letterSpacing: 0.8),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _mathCurve == 'vertical' ? Icons.arrow_downward_rounded : Icons.arrow_forward_rounded,
                    size: 14,
                    color: _accentColor,
                  ),
                  const SizedBox(width: 16),
                  const Text('•  Press R to Reload', style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Protected Logo HUD Renderer (Snap to Anchor with Adaptive Tint)
  Widget _buildProtectedLogoHud(Size size) {
    double? left, right, top, bottom;

    switch (_logoAnchor) {
      case 'top-right':
        right = 50; top = 35; break;
      case 'center':
        left = size.width / 2 - 50; top = size.height * _originY - 110; break;
      case 'bottom-left':
        left = 50; bottom = 40; break;
      case 'bottom-right':
        right = 50; bottom = 40; break;
      case 'top-left':
      default:
        left = 50; top = 35; break;
    }

    Widget logoImage = Image.asset(
      'assets/images/logo.png',
      width: 44,
      height: 44,
      fit: BoxFit.contain,
      errorBuilder: (c, e, s) => const Icon(Icons.bolt_rounded, color: Colors.cyanAccent),
    );

    // Adaptive Logo Tinting Feature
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
            const SizedBox(width: 12),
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
                        letterSpacing: 3.0,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _accentColor.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '2.0',
                        style: TextStyle(color: _accentColor, fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                    ),
                  ],
                ),
                Text(
                  'BY AS-INVENTIONS',
                  style: TextStyle(
                    color: _accentColor.withOpacity(0.7),
                    letterSpacing: 2.0,
                    fontSize: 9,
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

