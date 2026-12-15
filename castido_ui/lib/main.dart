import 'dart:async';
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
        scaffoldBackgroundColor: const Color(0xFF05070B),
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

class _CastidoHomeScreenState extends State<CastidoHomeScreen>
    with SingleTickerProviderStateMixin {
  late Timer _clockTimer;
  String _timeString = '';
  String _dateString = '';

  // Castido Data Bus Mock Apps
  final List<Map<String, dynamic>> _apps = [
    {'name': 'YouTube', 'icon': Icons.play_arrow_rounded, 'color': const Color(0xFFFF334B)},
    {'name': 'JioTV (Live)', 'icon': Icons.tv_rounded, 'color': const Color(0xFF0091FF)},
    {'name': 'XINO Control', 'icon': Icons.smart_toy_rounded, 'color': const Color(0xFF00F5D4)},
    {'name': 'Terminal', 'icon': Icons.terminal_rounded, 'color': const Color(0xFF38EF7D)},
    {'name': 'Media Player', 'icon': Icons.movie_filter_rounded, 'color': const Color(0xFFB5179E)},
    {'name': 'Settings', 'icon': Icons.settings_rounded, 'color': const Color(0xFFFFB703)},
  ];

  int _selectedIndex = 0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _updateTime();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) => _updateTime());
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
    setState(() {
      _selectedIndex = (_selectedIndex + delta) % _apps.length;
      if (_selectedIndex < 0) _selectedIndex += _apps.length;
    });
  }

  void _launchApp(String name) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF0F172A),
        content: Row(
          children: [
            const Icon(Icons.bolt_rounded, color: Colors.cyanAccent),
            const SizedBox(width: 10),
            Text(
              "Launching $name via AS-INVENTIONS Bus...",
              style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final centerOffset = Offset(size.width / 2, size.height * 0.63);
    const double radius = 220.0;

    return Scaffold(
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
              _launchApp(_apps[_selectedIndex]['name']);
            }
          }
        },
        child: Stack(
          children: [
            // Ambient Cyan Glow in Background
            Positioned(
              top: -80,
              left: size.width / 2 - 250,
              child: Container(
                width: 500,
                height: 350,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF00F5D4).withOpacity(0.06),
                ),
              ),
            ),

            // Top Status Bar: Official AS-INVENTIONS Logo & Clock
            Positioned(
              top: 30,
              left: 45,
              right: 45,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Official Logo + Brand Title
                  Row(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E5FF).withOpacity(0.5),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'assets/images/logo.png',
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(Icons.bolt_rounded, color: Colors.cyanAccent, size: 32),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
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
                                  letterSpacing: 2.5,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF00E5FF).withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  '2.0',
                                  style: TextStyle(
                                    color: Color(0xFF00E5FF),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            'BY AS-INVENTIONS',
                            style: TextStyle(
                              color: Colors.white38,
                              letterSpacing: 1.8,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // Real-time Clock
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

            // Center Ambient Logo Watermark (Behind Wheel)
            Positioned(
              left: centerOffset.dx - 45,
              top: centerOffset.dy - 120,
              child: Opacity(
                opacity: 0.18,
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 90,
                  height: 90,
                  fit: BoxFit.contain,
                  errorBuilder: (c, e, s) => const SizedBox(),
                ),
              ),
            ),

            // Center Orbit Wheel Apps
            ...List.generate(_apps.length, (index) {
              final angleStep = (2 * math.pi) / _apps.length;
              final currentAngle = (index - _selectedIndex) * angleStep - (math.pi / 2);

              final x = centerOffset.dx + radius * math.cos(currentAngle);
              final y = centerOffset.dy + radius * math.sin(currentAngle);

              final isSelected = index == _selectedIndex;

              return AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                left: x - (isSelected ? 46 : 32),
                top: y - (isSelected ? 46 : 32),
                child: GestureDetector(
                  onTap: () {
                    if (isSelected) {
                      _launchApp(_apps[index]['name']);
                    } else {
                      setState(() {
                        _selectedIndex = index;
                      });
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: isSelected ? 92 : 64,
                    height: isSelected ? 92 : 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected
                          ? _apps[index]['color'].withOpacity(0.22)
                          : const Color(0xFF0F141F),
                      border: Border.all(
                        color: isSelected ? _apps[index]['color'] : Colors.white24,
                        width: isSelected ? 3.0 : 1.2,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: _apps[index]['color'].withOpacity(0.65),
                                blurRadius: 28,
                                spreadRadius: 4,
                              )
                            ]
                          : [],
                    ),
                    child: Icon(
                      _apps[index]['icon'],
                      size: isSelected ? 44 : 28,
                      color: isSelected ? _apps[index]['color'] : Colors.white70,
                    ),
                  ),
                ),
              );
            }),

            // Selected App Title & Action
            Positioned(
              left: 0,
              right: 0,
              top: centerOffset.dy - 35,
              child: Column(
                children: [
                  Text(
                    _apps[_selectedIndex]['name'],
                    style: TextStyle(
                      fontSize: 28,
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

            // Bottom Navigation Remote Hint
            Positioned(
              bottom: 25,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.arrow_back_rounded, size: 16, color: Color(0xFF00E5FF)),
                  const SizedBox(width: 8),
                  const Text(
                    'Use LEFT / RIGHT Arrows to Rotate Orbit',
                    style: TextStyle(color: Colors.white54, fontSize: 13, letterSpacing: 1.0),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xFF00E5FF)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
