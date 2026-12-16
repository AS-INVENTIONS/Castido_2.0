import 'package:flutter/material.dart';

enum CastidoLogLevel { info, success, warn, error }

class CastidoLogEntry {
  final String time;
  final CastidoLogLevel level;
  final String message;

  CastidoLogEntry({
    required this.time,
    required this.level,
    required this.message,
  });
}

class CastidoLogger {
  static final ValueNotifier<List<CastidoLogEntry>> logs =
      ValueNotifier<List<CastidoLogEntry>>([]);

  static void _add(CastidoLogLevel level, String msg) {
    final now = DateTime.now();
    final t =
        "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";
    final current = List<CastidoLogEntry>.from(logs.value);
    current.add(CastidoLogEntry(time: t, level: level, message: msg));
    if (current.length > 150) {
      current.removeRange(0, current.length - 150);
    }
    logs.value = current;
  }

  static void info(String msg) => _add(CastidoLogLevel.info, msg);
  static void success(String msg) => _add(CastidoLogLevel.success, msg);
  static void warn(String msg) => _add(CastidoLogLevel.warn, msg);
  static void error(String msg) => _add(CastidoLogLevel.error, msg);
  static void clear() => logs.value = [];
}

class CastidoLiveLogOverlay extends StatefulWidget {
  final Color accentColor;
  final VoidCallback onClose;

  const CastidoLiveLogOverlay({
    super.key,
    required this.accentColor,
    required this.onClose,
  });

  @override
  State<CastidoLiveLogOverlay> createState() => _CastidoLiveLogOverlayState();
}

class _CastidoLiveLogOverlayState extends State<CastidoLiveLogOverlay> {
  double _right = 22.0;
  double _bottom = 22.0;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Color _levelColor(CastidoLogLevel lvl) {
    switch (lvl) {
      case CastidoLogLevel.success:
        return const Color(0xFF38EF7D);
      case CastidoLogLevel.warn:
        return const Color(0xFFFFB703);
      case CastidoLogLevel.error:
        return Colors.redAccent;
      case CastidoLogLevel.info:
        return widget.accentColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: _right,
      bottom: _bottom,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 460,
          height: 230,
          decoration: BoxDecoration(
            color: const Color(0xDD060B16),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.accentColor.withOpacity(0.55),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.55),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            children: [
              GestureDetector(
                onPanUpdate: (d) {
                  setState(() {
                    _right = (_right - d.delta.dx).clamp(8.0, 900.0);
                    _bottom = (_bottom - d.delta.dy).clamp(8.0, 600.0);
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                    border: Border(
                      bottom: BorderSide(color: Colors.white.withOpacity(0.08)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.terminal_rounded, size: 15, color: widget.accentColor),
                      const SizedBox(width: 8),
                      const Text(
                        'CASTIDO LIVE LOGS (Drag to move)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        onTap: CastidoLogger.clear,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            'Clear',
                            style: TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: widget.onClose,
                        child: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<List<CastidoLogEntry>>(
                  valueListenable: CastidoLogger.logs,
                  builder: (context, entries, _) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (_scrollCtrl.hasClients) {
                        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
                      }
                    });
                    if (entries.isEmpty) {
                      return const Center(
                        child: Text(
                          'Waiting for live OS events...',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      );
                    }
                    return ListView.builder(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.all(10),
                      itemCount: entries.length,
                      itemBuilder: (context, i) {
                        final e = entries[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: SelectableText.rich(
                            TextSpan(
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                height: 1.3,
                              ),
                              children: [
                                TextSpan(
                                  text: '[${e.time}] ',
                                  style: const TextStyle(color: Colors.white38),
                                ),
                                TextSpan(
                                  text: e.message,
                                  style: TextStyle(color: _levelColor(e.level)),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
