import 'dart:async';
import 'package:flutter/material.dart';
import 'package:dart_eval/dart_eval.dart';
import 'package:flutter_eval/flutter_eval.dart';

import 'security_guard.dart';

class CastidoEvalCanvas extends StatefulWidget {
  final String scriptCode;
  final Color accentColor;
  final void Function(String action, String payload) onBridgeTrigger;
  final void Function(String errorMsg) onEvalError;

  const CastidoEvalCanvas({
    super.key,
    required this.scriptCode,
    required this.accentColor,
    required this.onBridgeTrigger,
    required this.onEvalError,
  });

  @override
  State<CastidoEvalCanvas> createState() => _CastidoEvalCanvasState();
}

class _CastidoEvalCanvasState extends State<CastidoEvalCanvas> {
  Runtime? _runtime;
  String? _error;
  Timer? _frameTimer;
  double _t = 0.0;
  String _searchQuery = '';
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _compileScript();
  }

  @override
  void didUpdateWidget(covariant CastidoEvalCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scriptCode != widget.scriptCode) {
      _compileScript();
    }
  }

  void _compileScript() {
    _frameTimer?.cancel();
    _runtime = null;
    _error = null;

    final report = CastidoSecurityGuard.scanScript(widget.scriptCode);
    if (!report.isSafe) {
      setState(() {
        _error = 'SECURITY GUARD BLOCKED:\n${report.violations.join('\n')}';
      });
      widget.onEvalError(_error!);
      return;
    }

    try {
      final compiler = Compiler();
      compiler.addPlugin(flutterEvalPlugin);

      final program = compiler.compile({
        'castido_theme': {
          'main.dart': widget.scriptCode,
        },
      });

      final runtime = Runtime.ofProgram(program);
      runtime.addPlugin(flutterEvalPlugin);

      setState(() {
        _runtime = runtime;
        _t = 0.0;
      });

      if (widget.scriptCode.contains('t')) {
        _frameTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
          if (mounted) {
            setState(() => _t += 0.033);
          }
        });
      }
    } catch (e) {
      setState(() => _error = 'Eval Compile Error: $e');
      widget.onEvalError(_error!);
    }
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Container(
          width: 580,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF1F0A0A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.redAccent, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.security_rounded, color: Colors.redAccent, size: 42),
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_runtime == null) {
      return Center(child: CircularProgressIndicator(color: widget.accentColor));
    }

    try {
      // dart_eval 1.0.2 executeLib with named arguments map
      final result = _runtime!.executeLib(
        'package:castido_theme/main.dart',
        'buildUI',
        arguments: {
          't': _t,
          'query': _searchQuery,
          'selectedIdx': _selectedIndex,
          'castidoTrigger': (String action, String payload) {
            if (action == 'search') {
              Future.microtask(() {
                if (mounted) setState(() => _searchQuery = payload);
              });
            } else if (action == 'select_idx') {
              final idx = int.tryParse(payload) ?? 0;
              Future.microtask(() {
                if (mounted) setState(() => _selectedIndex = idx);
              });
            } else {
              widget.onBridgeTrigger(action, payload);
            }
          },
        },
      );

      final widgetRes = result is $Value ? result.$value : result;
      return widgetRes as Widget;
    } catch (e) {
      return Center(
        child: Text(
          'Eval Runtime Error: $e',
          style: const TextStyle(color: Colors.orangeAccent),
        ),
      );
    }
  }
}
