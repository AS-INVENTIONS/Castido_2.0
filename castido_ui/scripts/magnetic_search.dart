import 'dart:math';
import 'package:flutter/material.dart';

Widget buildUI(double t, String query, int selectedIdx, dynamic trigger) {
  final names = ['YouTube', 'JioTV', 'XINO', 'Terminal', 'Music', 'Settings'];
  final cmds = ['chromium --kiosk https://youtube.com/tv', '', '', 'x-terminal-emulator', 'mpv', ''];
  final colors = [
    Color(0xFFFF334B),
    Color(0xFF0091FF),
    Color(0xFF00F5D4),
    Color(0xFF38EF7D),
    Color(0xFFB5179E),
    Color(0xFFFFB703),
  ];
  final q = query.trim().toLowerCase();
  final bool cursorOn = ((t * 2).toInt() % 2) == 0;

  final List<Widget> appWidgets = [];
  for (int i = 0; i < names.length; i++) {
    final nameLower = names[i].toLowerCase();
    double match = 0.0;
    if (q.isNotEmpty) {
      if (nameLower == q) {
        match = 1.0;
      } else if (nameLower.startsWith(q)) {
        match = 0.4 + (0.55 * (q.length / nameLower.length));
      } else if (nameLower.contains(q)) {
        match = 0.35;
      }
    }
    final double roamX = 560.0 + sin(t * 1.4 + i * 1.3) * 360.0;
    final double roamY = 430.0 + cos(t * 1.1 + i * 1.7) * 180.0;
    final double targetX = 560.0 + ((i - 2.5) * 125.0);
    final double targetY = 200.0;
    final double x = ((1.0 - match) * roamX) + (match * targetX);
    final double y = ((1.0 - match) * roamY) + (match * targetY);
    final double boxSize = 72.0 + (match * 34.0);
    final bool isSelected = (i == selectedIdx) || match > 0.8;

    appWidgets.add(
      Positioned(
        left: x - (boxSize / 2),
        top: y - (boxSize / 2),
        child: GestureDetector(
          onTap: () {
            trigger('launch_cmd', cmds[i]);
          },
          child: Container(
            width: boxSize,
            height: boxSize,
            decoration: BoxDecoration(
              color: colors[i],
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white, width: isSelected ? 3.0 : 1.0),
            ),
            child: Center(
              child: Text(
                names[i],
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12 + (match * 4),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  return Stack(
    children: [
      Positioned(
        left: 340,
        top: 60,
        child: GestureDetector(
          onTap: () => trigger('focus_search', ''),
          child: Container(
            width: 440,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Color(0xFF00F5D4), width: 1.5),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: Color(0xFF00F5D4)),
                SizedBox(width: 12),
                Text(
                  q.isEmpty
                      ? 'Click & Type to Search${cursorOn ? "|" : " "}'
                      : 'Query: $q${cursorOn ? "|" : " "}',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      ),
      ...appWidgets,
    ],
  );
}
