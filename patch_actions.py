import re

file_path = "castido_ui/lib/main.dart"

with open(file_path, "r") as f:
    code = f.read()

# 1. Add Universal Action Handler
action_handler_code = """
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
"""

if "_handleOverlayAction" not in code:
    code = code.replace("void _updateTime() {", action_handler_code + "\n  void _updateTime() {")

# 2. Wrap Generic Overlay in GestureDetector + Mouse Click Cursor
old_return = """    // Direct Positioned child without crashing nested Positioned!
    return Positioned(
      left: posX,
      top: posY,
      child: childWidget,
    );"""

new_return = """    // Clickable Interactive Overlay with Mouse Cursor & Action Dispatcher
    return Positioned(
      left: posX,
      top: posY,
      child: MouseRegion(
        cursor: (overlay['action'] != null || overlay['command'] != null)
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: () => _handleOverlayAction(overlay),
          child: childWidget,
        ),
      ),
    );"""

if "Clickable Interactive Overlay" not in code:
    code = code.replace(old_return, new_return)

with open(file_path, "w") as f:
    f.write(code)

print("=" * 60)
print("🎯 SUCCESS: Overlay Buttons are now 100% INTERACTIVE & CLICKABLE!")
print("=" * 60)
