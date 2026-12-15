import os

path = "castido_ui/lib/main.dart"

with open(path, "r") as f:
    code = f.read()

def replace_dart_method(src, sig, replacement):
    idx = src.find(sig)
    if idx == -1:
        raise ValueError(f"Signature not found: {sig}")
    start_brace = src.find("{", idx)
    depth = 0
    i = start_brace
    in_s = False
    in_d = False
    while i < len(src):
        ch = src[i]
        prev = src[i - 1] if i > 0 else ""
        if ch == "'" and not in_d and prev != "\\":
            in_s = not in_s
        elif ch == '"' and not in_s and prev != "\\":
            in_d = not in_d
        elif not in_s and not in_d:
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    return src[:idx] + replacement + src[i + 1:]
        i += 1
    raise ValueError(f"Matching brace not found for: {sig}")

# Ensure _handleOverlayAction exists
action_handler = """  // Universal Overlay Action & Command Dispatcher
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
"""

if "void _handleOverlayAction(" not in code:
    code = code.replace("  void _updateTime() {", action_handler + "\n  void _updateTime() {")

new_overlay_method = """Widget _buildGenericOverlay(Map<String, dynamic> overlay, Size size) {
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
  }"""

new_icon_method = """IconData _getIconData(String? iconName) {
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
  }"""

code = replace_dart_method(code, "Widget _buildGenericOverlay(Map<String, dynamic> overlay, Size size)", new_overlay_method)
code = replace_dart_method(code, "IconData _getIconData(String? iconName)", new_icon_method)

with open(path, "w") as f:
    f.write(code)

# Strict Verification
checks = {
    "Action Dispatcher (_handleOverlayAction)": "void _handleOverlayAction(" in code,
    "GestureDetector (HitTestBehavior.opaque)": "HitTestBehavior.opaque" in code,
    "Mouse Click Cursor": "SystemMouseCursors.click" in code,
    "Up/Down Arrow Icons": "Icons.arrow_upward_rounded" in code and "Icons.arrow_downward_rounded" in code,
    "Button Box Background (overlay['bg'])": "overlay['bg']" in code,
}

print("=" * 60)
print("🔍 CASTIDO 2.0 STRICT PATCH VERIFICATION:")
print("=" * 60)
all_ok = True
for name, ok in checks.items():
    print(f"{'✅' if ok else '❌'} {name}")
    if not ok:
        all_ok = False
print("=" * 60)
if not all_ok:
    raise SystemExit("Patch failed verification!")
print("🚀 ALL CHECKS PASSED! Ready to git push!")
