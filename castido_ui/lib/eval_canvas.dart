import 'dart:async';
import 'package:flutter/material.dart';
import 'package:dart_eval/dart_eval.dart';
import 'package:dart_eval/dart_eval_security.dart';
import 'package:flutter_eval/flutter_eval.dart';

import 'security_guard.dart';
import 'castido_logger.dart';

class CastidoEvalCanvas extends StatefulWidget {
  final String scriptCode;
  final Color accentColor;
  final String searchQuery;
  final int selectedIndex;
  final String settingsJson;
  final String appsJson;
  final ValueChanged<String>? onSearchChanged;
  final ValueChanged<int>? onSelectedIndexChanged;
  final void Function(String action, String payload) onBridgeTrigger;
  final void Function(String errorMsg) onEvalError;

  const CastidoEvalCanvas({
    super.key,
    required this.scriptCode,
    required this.accentColor,
    this.searchQuery = '',
    this.selectedIndex = 0,
    this.settingsJson = '{}',
    this.appsJson = '[]',
    this.onSearchChanged,
    this.onSelectedIndexChanged,
    required this.onBridgeTrigger,
    required this.onEvalError,
  });

  @override
  State<CastidoEvalCanvas> createState() => _CastidoEvalCanvasState();
}

class _CastidoEvalCanvasState extends State<CastidoEvalCanvas> with WidgetsBindingObserver {
  Runtime? _runtime;
  String? _error;
  Timer? _frameTimer;
  double _t = 0.0;
  bool _isHidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

    if (widget.scriptCode.trim().isEmpty) {
      setState(() => _error = 'Eval Error: No script or scriptFile content loaded.');
      widget.onEvalError(_error!);
      return;
    }

    final report = CastidoSecurityGuard.scanScript(widget.scriptCode);
    if (!report.isSafe) {
      setState(() {
        _error = 'SECURITY GUARD BLOCKED:\n${report.violations.join('\n')}';
      });
      widget.onEvalError(_error!);
      return;
    }

    try {
      CastidoLogger.info('Eval: Compiling script (${widget.scriptCode.length} chars)...');
      final compiler = Compiler();
      compiler.addPlugin(flutterEvalPlugin);

      final program = compiler.compile({
        'castido_theme': {
          'main.dart': widget.scriptCode,
        },
      });

      final runtime = Runtime.ofProgram(program);
      runtime.addPlugin(flutterEvalPlugin);
      // Scoped strictly to Castido's local loopback icon bridge (external internet stays 100% blocked!)
      runtime.grant(NetworkPermission.url('http://127.0.0.1:2026/api/app_icon'));
      runtime.grant(NetworkPermission.url('http://127.0.0.1:2026'));

      CastidoLogger.success('Eval: Script compiled & running.');
      setState(() {
        _runtime = runtime;
        _t = 0.0;
      });

      if (RegExp(r'\bt\b').hasMatch(widget.scriptCode)) {
        _frameTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
          if (mounted && !_isHidden) {
            setState(() => _t += 0.033);
          }
        });
      }
    } catch (e, stack) {
      debugPrint('❌ EVAL COMPILE EXCEPTION: $e\n$stack');
      CastidoLogger.error('Eval Compile Error: $e');
      setState(() => _error = 'Eval Compile Error: $e');
      widget.onEvalError(_error!);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hidden = (state == AppLifecycleState.hidden || state == AppLifecycleState.paused);
    if (hidden != _isHidden) {
      _isHidden = hidden;
      CastidoLogger.info(hidden ? 'Eval Canvas: Auto-paused (Hidden)' : 'Eval Canvas: Resumed');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
      final bool acceptsSettings =
          RegExp(r'\bWidget\s+buildUI\s*\([^)]*\bsettingsJson\b[^)]*\)').hasMatch(widget.scriptCode);
      final bool acceptsApps =
          RegExp(r'\bWidget\s+buildUI\s*\([^)]*\bappsJson\b[^)]*\)').hasMatch(widget.scriptCode);
      final Map<String, dynamic> execArgs = {
        't': _t,
        'query': widget.searchQuery,
        'selectedIdx': widget.selectedIndex,
        if (acceptsSettings) 'settingsJson': widget.settingsJson,
        if (acceptsApps) 'appsJson': widget.appsJson,
        'trigger': (dynamic actionObj, dynamic payloadObj) {
            final action = actionObj?.toString() ?? '';
            final payload = payloadObj?.toString() ?? '';
            if (action == 'search') {
              Future.microtask(() => widget.onSearchChanged?.call(payload));
            } else if (action == 'select_idx') {
              final idx = int.tryParse(payload) ?? 0;
              Future.microtask(() => widget.onSelectedIndexChanged?.call(idx));
            } else {
              Future.microtask(() => widget.onBridgeTrigger(action, payload));
            }
        },
      };
      final result = _runtime!.executeLib(
        'package:castido_theme/main.dart',
        'buildUI',
        arguments: execArgs,
      );

      if (result is Widget) return result;
      return (result as dynamic).$value as Widget;
    } catch (e, stack) {
      debugPrint('❌ EVAL RUNTIME EXCEPTION: $e\n$stack');
      CastidoLogger.error('Eval Runtime Error: $e');
      return Center(
        child: Text(
          'Eval Runtime Error: $e',
          style: const TextStyle(color: Colors.orangeAccent),
        ),
      );
    }
  }
}
