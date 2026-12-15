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
      title: 'Castido 2.0',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF07090E),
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

  // App list (Castido Data Bus Mock)
  final List<Map<String, dynamic>> _apps = [
    {'name': 'YouTube', 'icon': Icons.play_arrow_rounded, 'color': Colors.redAccent},
    {'name': 'JioTV (Live)', 'icon': Icons.tv_rounded, 'color': Colors.blueAccent},
    {'name': 'XINO Control', 'icon': Icons.smart_toy_rounded, 'color': Colors.tealAccent},
    {'name': 'Terminal', 'icon': Icons.terminal_rounded, 'color': Colors.greenAccent},
    {'name': 'Media Player', 'icon': Icons.movie_filter_rounded, 'color': Colors.purpleAccent},
    {'name': 'Settings', 'icon': Icons.settings_rounded, 'color': Colors.amberAccent},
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
        backgroundColor: const Color(0xFF1E293B),
        content: Text(
          "Launching $name via Castido Bus...",
          style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold),
        ),
        duration: const Duration(milliseconds: 1500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final centerOffset = Offset(size.width / 2, size.height * 0.62);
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
            // Background subtle gradient glow
            Positioned(
              top: -100,
              left: size.width / 2 - 250,
              child: Container(
                width: 500,
                height: 350,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.cyanAccent.withOpacity(0.08),
                ),
              ),
            ),

            // Top Status Bar: Branding & Clock
            Positioned(
              top: 35,
              left: 50,
              right: 50,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.cyanAccent.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.cyanAccent.withOpacity(0.4)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.hub_rounded, color: Colors.cyanAccent, size: 16),
                            SizedBox(width: 8),
                            Text(
                              'CASTIDO 2.0',
                              style: TextStyle(
                                color: Colors.cyanAccent,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 15),
                      const Text(
                        'OS SHELL',
                        style: TextStyle(color: Colors.white38, letterSpacing: 1.5, fontSize: 12),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _timeString,
                        style: const TextStyle(
                          fontSize: 32,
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

            // Center Orbit Wheel Apps
            ...List.generate(_apps.length, (index) {
              // Calculate circular angle based on selected index
              final angleStep = (2 * math.pi) / _apps.length;
              final currentAngle = (index - _selectedIndex) * angleStep - (math.pi / 2);

              final x = centerOffset.dx + radius * math.cos(currentAngle);
              final y = centerOffset.dy + radius * math.sin(currentAngle);

              final isSelected = index == _selectedIndex;

              return AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                left: x - (isSelected ? 45 : 32),
                top: y - (isSelected ? 45 : 32),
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
                    width: isSelected ? 90 : 64,
                    height: isSelected ? 90 : 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected
                          ? _apps[index]['color'].withOpacity(0.25)
                          : const Color(0xFF131722),
                      border: Border.all(
                        color: isSelected ? _apps[index]['color'] : Colors.white24,
                        width: isSelected ? 3.0 : 1.2,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: _apps[index]['color'].withOpacity(0.6),
                                blurRadius: 25,
                                spreadRadius: 3,
                              )
                            ]
                          : [],
                    ),
                    child: Icon(
                      _apps[index]['icon'],
                      size: isSelected ? 42 : 28,
                      color: isSelected ? _apps[index]['color'] : Colors.white70,
                    ),
                  ),
                ),
              );
            }),

            // Center Selection Label (App Name & Action)
            Positioned(
              left: 0,
              right: 0,
              top: centerOffset.dy - 35,
              child: Column(
                children: [
                  Text(
                    _apps[_selectedIndex]['name'],
                    style: TextStyle(
                      fontSize: 26,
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

            // Bottom Navigation Hint (TV Remote Friendly)
            Positioned(
              bottom: 25,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.arrow_back_rounded, size: 16, color: Colors.cyanAccent.withOpacity(0.7)),
                  const SizedBox(width: 6),
                  const Text(
                    'Use LEFT / RIGHT Arrows to Rotate Orbit',
                    style: TextStyle(color: Colors.white54, fontSize: 13, letterSpacing: 1.0),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded, size: 16, color: Colors.cyanAccent.withOpacity(0.7)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
