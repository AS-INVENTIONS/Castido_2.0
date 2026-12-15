import 'dart:math' as math;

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
      if (op == '+') {
        _pos++;
        v += _parseTerm();
      } else if (op == '-') {
        _pos++;
        v -= _parseTerm();
      } else {
        break;
      }
    }
    return v;
  }

  double _parseTerm() {
    double v = _parseFactor();
    while (_pos < input.length) {
      final op = input[_pos];
      if (op == '*') {
        _pos++;
        v *= _parseFactor();
      } else if (op == '/') {
        _pos++;
        final d = _parseFactor();
        v = (d != 0 ? v / d : 0.0);
      } else {
        break;
      }
    }
    return v;
  }

  double _parseFactor() {
    if (_pos >= input.length) return 0.0;
    if (input[_pos] == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (input[_pos] == '+') {
      _pos++;
      return _parseFactor();
    }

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
          case 'sin':
            return math.sin(arg);
          case 'cos':
            return math.cos(arg);
          case 'abs':
            return arg.abs();
          case 'sqrt':
            return (arg >= 0 ? math.sqrt(arg) : 0.0);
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
