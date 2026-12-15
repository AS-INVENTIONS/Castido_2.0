import re

file_path = "castido_ui/lib/main.dart"

with open(file_path, "r") as f:
    code = f.read()

# 1. Add _bgImageUrl variable if not present
if "String _bgImageUrl =" not in code:
    code = code.replace(
        'List<Color> _gradientColors = [];',
        'List<Color> _gradientColors = [];\n  String _bgImageUrl = "";'
    )

# 2. Parse image from JSON background
if "_bgImageUrl = bg['image']" not in code:
    code = code.replace(
        "_bgColor = _parseColor(bg['color'], fallback: _bgColor);",
        "_bgColor = _parseColor(bg['color'], fallback: _bgColor);\n            _bgImageUrl = bg['image'] ?? '';"
    )

# 3. Add DecorationImage to BoxDecoration
old_box_deco = '''    BoxDecoration backgroundDecoration;
    if (_gradientColors.isNotEmpty) {'''

new_box_deco = '''    DecorationImage? bgImageDeco;
    if (_bgImageUrl.isNotEmpty) {
      if (_bgImageUrl.startsWith('http')) {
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
              begin: _gradientDirection == 'horizontal' ? Alignment.centerLeft : Alignment.topCenter,
              end: _gradientDirection == 'horizontal' ? Alignment.centerRight : Alignment.bottomCenter,
              colors: _gradientColors,
            )
          : null,
    );
    if (false) {'''

if "bgImageDeco" not in code:
    code = code.replace(old_box_deco, new_box_deco)

# 4. FIX THE FATAL OVERLAY POSITIONED BUG!
# Old bad code: child: anchor == 'center' ? FractionalTranslation(..., child: Positioned(...))
# Fix: Directly return Positioned with clean FractionalTranslation
bad_overlay_return = '''    // Anchor calculation
    return Positioned(
      left: anchor == 'left' ? posX : (anchor == 'center' ? null : null),
      right: anchor == 'right' ? (size.width - posX) : null,
      top: anchor == 'top' ? posY : (anchor == 'center' ? null : null),
      bottom: anchor == 'bottom' ? (size.height - posY) : null,
      child: anchor == 'center'
          ? FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: Positioned(
                left: posX,
                top: posY,
                child: childWidget,
              ),
            )
          : childWidget,
    );'''

clean_overlay_return = '''    // Clean Bug-Free Positioned Overlay
    return Positioned(
      left: posX,
      top: posY,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: childWidget,
      ),
    );'''

if "Clean Bug-Free Positioned Overlay" not in code:
    code = code.replace(bad_overlay_return, clean_overlay_return)

with open(file_path, "w") as f:
    f.write(code)

print(" SUCCESS: Main.dart patched! Overlays unblocked & Wallpaper image fetcher ready!")
