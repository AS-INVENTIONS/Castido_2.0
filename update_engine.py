import re

main_dart_path = "castido_ui/lib/main.dart"
theme_json_path = "castido_ui/theme.json"

# 1. Custom Math Parser class in pure Dart (Zero External Packages)
math_parser_code = '''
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
'''

# Read main.dart
with open(main_dart_path, "r") as f:
    code = f.read()

# Add Math Parser at top if not present
if "CastidoMathEngine" not in code:
    code = code.replace("void main() {", math_parser_code + "\nvoid main() {")

# Add variables for custom formulas
if "String _formulaX =" not in code:
    code = code.replace(
        'String _cardShape = "rounded";',
        'String _cardShape = "rounded";\n  String _formulaX = "";\n  String _formulaY = "";'
    )

# Inject formula reading into _loadExternalJsonTheme
if "deck['formulaX']" not in code:
    code = code.replace(
        "_cardRadius = (deck['cardRadius'] as num?)?.toDouble() ?? _cardRadius;",
        "_cardRadius = (deck['cardRadius'] as num?)?.toDouble() ?? _cardRadius;\n            _formulaX = deck['formulaX'] ?? '';\n            _formulaY = deck['formulaY'] ?? '';"
    )

# Inject custom math curve into _computeItemPosition
custom_case = '''      case 'custom':
        final mathVars = {
          'dist': dist.toDouble(),
          'spacing': _spacing,
          'w': size.width,
          'h': size.height,
        };
        final customX = CastidoMathEngine.evaluate(_formulaX, mathVars);
        final customY = CastidoMathEngine.evaluate(_formulaY, mathVars);
        return Offset(origin.dx + customX, origin.dy + customY);

      case 'horizontal':'''

if "case 'custom':" not in code:
    code = code.replace("case 'horizontal':", custom_case)

with open(main_dart_path, "w") as f:
    f.write(code)

# 2. Update theme.json with a Live Custom Math Formula (Sine-Wave Orbit)
theme_custom_json = '''{
  "themeName": "Parametric Sine-Wave Deck",
  "backgroundColor": "#030508",
  "accentColor": "#00E5FF",
  "logoAnchor": "top-left",
  "logoOpacity": 0.95,
  "logoTint": "auto",

  "heroCanvas": {
    "enabled": true,
    "mode": "selected_app_expand",
    "opacity": 0.35
  },

  "clock": {
    "enabled": true,
    "x": "82%",
    "y": "5%",
    "fontSize": 34
  },

  "appsDeck": {
    "mathCurve": "custom",
    "formulaX": "dist * 140",
    "formulaY": "sin(dist * 0.8) * 75",
    "origin": { "x": "50%", "y": "62%" },
    "spacing": 140,
    "focusedScale": 1.45,
    "unfocusedScale": 0.85,
    "unfocusedOpacity": 0.45,
    "cardShape": "rounded",
    "cardRadius": 22
  },

  "apps": [
    {
      "name": "YouTube",
      "icon": "play",
      "color": "#FF334B",
      "command": "chromium --kiosk https://youtube.com/tv"
    },
    {
      "name": "JioTV Live",
      "icon": "tv",
      "color": "#0091FF",
      "command": "waydroid app launch com.jio.jioplay.tv"
    },
    {
      "name": "XINO 4.0 Brain",
      "icon": "robot",
      "color": "#00F5D4",
      "command": "x-terminal-emulator -e python3 -m http.server 8080"
    },
    {
      "name": "Terminal",
      "icon": "terminal",
      "color": "#38EF7D",
      "command": "x-terminal-emulator"
    },
    {
      "name": "Media Player",
      "icon": "movie",
      "color": "#B5179E",
      "command": "mpv"
    },
    {
      "name": "Settings",
      "icon": "settings",
      "color": "#FFB703",
      "command": ""
    }
  ]
}
'''

with open(theme_json_path, "w") as f:
    f.write(theme_custom_json)

print(" SUCCESS: CastidoMathEngine injected & theme.json updated with Custom Formula!")
