import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const CastidoOSApp());
}

class CastidoOSApp extends StatelessWidget {
  const CastidoOSApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Castido 2.0 - AS-INVENTIONS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF04060A),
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

  String _themeName = "Cyber Glow";
  Color _backgroundColor = const Color(0xFF04060A);
  Color _accentColor = const Color(0xFF00E5FF);
  double _orbitRadius = 185.0;
  List<Map<String, dynamic>> _apps = [];

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadDefaultTheme();
    _loadExternalJsonTheme();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _updateTime());
  }

  void _loadDefaultTheme() {
    _apps = [
      {'name': 'YouTube', 'icon': Icons.play_arrow_rounded, 'color': const Color(0xFFFF334B), 'cmd': 'chromium --kiosk https://youtube.com/tv'},
      {'name': 'JioTV (Live)', 'icon': Icons.tv_rounded, 'color': const Color(0xFF0091FF), 'cmd': 'waydroid app launch com.jio.jioplay.tv'},
      {'name': 'XINO Control', 'icon': Icons.smart_toy_rounded, 'color': const Color(0xFF00F5D4), 'cmd': 'echo XINO'},
      {'name': 'Terminal', 'icon': Icons.terminal_rounded, 'color': const Color(0xFF38EF7D), 'cmd': 'x-terminal-emulator'},
      {'name': 'Media Player', 'icon': Icons.movie_filter_rounded, 'color': const Color(0xFFB5179E), 'cmd': 'mpv'},
      {'name': 'Settings', 'icon': Icons.settings_rounded, 'color': const Color(0xFFFFB703), 'cmd': ''},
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
          if (data['backgroundColor'] != null) {
            _backgroundColor = Color(int.parse(data['backgroundColor'].replaceFirst('#', '0xFF')));
          }
          if (data['accentColor'] != null) {
            _accentColor = Color(int.parse(data['accentColor'].replaceFirst('#', '0xFF')));
          }
          if (data['orbitRadius'] != null) {
            _orbitRadius = (data['orbitRadius'] as num).toDouble();
          }

          if (data['apps'] != null) {
            _apps = (data['apps'] as List).map((app) {
              return {
                'name': app['name'] ?? 'App',
                'icon': _getIconData(app['icon']),
                'color': Color(int.parse((app['color'] ?? '#00E5FF').replaceFirst('#', '0xFF'))),
                'cmd': app['command'] ?? '',
              };
            }).toList();
          }
          _selectedIndex = 0;
        });

        _showNotification("Theme '$_themeName' Loaded via JSON!");
      }
    } catch (e) {
      _showNotification("JSON Error: Using Default Theme");
    }
  }

  IconData _getIconData(String? iconName) {
    switch (iconName?.toLowerCase()) {
      case 'tv': return Icons.tv_rounded;
      case 'robot': return Icons.smart_toy_rounded;
      case 'terminal': return Icons.terminal_rounded;
      case 'movie': return Icons.movie_filter_rounded;
      case 'settings': return Icons.settings_rounded;
      case 'web': return Icons.language_rounded;
      case 'music': return Icons.music_note_rounded;
      default: return Icons.play_arrow_rounded;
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

  void _showNotification(String msg) {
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
    _showNotification("Launching ${app['name']}...");
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final centerOffset = Offset(size.width / 2, size.height * 0.58);

    return Scaffold(
      backgroundColor: _backgroundColor,
      body: KeyboardListener(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (KeyEvent event) {
          if (event is KeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _rotate(-1);
            } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              _rotate(1);
            } else if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.select) {
              _launchApp(_apps[_selectedIndex]);
            } else if (event.logicalKey == LogicalKeyboardKey.keyR) {
              _loadExternalJsonTheme();
            }
          }
        },
        child: Stack(
          children: [
            Positioned(
              top: -100,
              left: size.width / 2 - 250,
              child: Container(
                width: 500,
                height: 350,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _accentColor.withOpacity(0.06),
                ),
              ),
            ),

            // Top Status Bar: Clean Symmetric Brand Text & Clock
            Positioned(
              top: 36,
              left: 55,
              right: 55,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'CASTIDO',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 3.5,
                              fontSize: 26,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: _accentColor.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _accentColor.withOpacity(0.4)),
                            ),
                            child: Text(
                              '2.0',
                              style: TextStyle(
                                color: _accentColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'BY AS-INVENTIONS',
                        style: TextStyle(
                          color: _accentColor.withOpacity(0.65),
                          letterSpacing: 2.5,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _timeString,
                        style: const TextStyle(
                          fontSize: 34,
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
                ],
              ),
            ),

            // Center Ambient Logo Watermark
            Positioned(
              left: centerOffset.dx - 48,
              top: centerOffset.dy - 120,
              child: Opacity(
                opacity: 0.22,
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 96,
                  height: 96,
                  fit: BoxFit.contain,
                  errorBuilder: (c, e, s) => const SizedBox(),
                ),
              ),
            ),

            // Center Orbit Wheel Apps (185 radius)
            if (_apps.isNotEmpty)
              ...List.generate(_apps.length, (index) {
                final angleStep = (2 * math.pi) / _apps.length;
                final currentAngle = (index - _selectedIndex) * angleStep - (math.pi / 2);

                final x = centerOffset.dx + _orbitRadius * math.cos(currentAngle);
                final y = centerOffset.dy + _orbitRadius * math.sin(currentAngle);

                final isSelected = index == _selectedIndex;

                return AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutBack,
                  left: x - (isSelected ? 44 : 30),
                  top: y - (isSelected ? 44 : 30),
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
                      duration: const Duration(milliseconds: 280),
                      width: isSelected ? 88 : 60,
                      height: isSelected ? 88 : 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isSelected
                            ? _apps[index]['color'].withOpacity(0.24)
                            : const Color(0xFF0F1420),
                        border: Border.all(
                          color: isSelected ? _apps[index]['color'] : Colors.white24,
                          width: isSelected ? 2.8 : 1.2,
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: _apps[index]['color'].withOpacity(0.65),
                                  blurRadius: 26,
                                  spreadRadius: 3,
                                )
                              ]
                            : [],
                      ),
                      child: Icon(
                        _apps[index]['icon'],
                        size: isSelected ? 42 : 26,
                        color: isSelected ? _apps[index]['color'] : Colors.white70,
                      ),
                    ),
                  ),
                );
              }),

            // Selected App Title & Action
            if (_apps.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                top: centerOffset.dy - 35,
                child: Column(
                  children: [
                    Text(
                      _apps[_selectedIndex]['name'],
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        color: _apps[_selectedIndex]['color'],
                        letterSpacing: 1.2,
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
                        'Press ENTER or Click to Launch',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // Bottom Navigation Remote Hint & Reload Prompt
            Positioned(
              bottom: 22,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.arrow_back_rounded, size: 15, color: _accentColor),
                  const SizedBox(width: 8),
                  const Text(
                    'LEFT / RIGHT to Rotate Orbit  •  Press R to Reload Theme',
                    style: TextStyle(color: Colors.white54, fontSize: 13, letterSpacing: 0.8),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded, size: 15, color: _accentColor),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
