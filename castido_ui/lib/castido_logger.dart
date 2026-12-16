import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    if (current.length > 200) {
      current.removeRange(0, current.length - 200);
    }
    logs.value = current;
  }

  static void info(String msg) => _add(CastidoLogLevel.info, msg);
  static void success(String msg) => _add(CastidoLogLevel.success, msg);
  static void warn(String msg) => _add(CastidoLogLevel.warn, msg);
  static void error(String msg) => _add(CastidoLogLevel.error, msg);
  static void clear() => logs.value = [];

  static String exportText() {
    return logs.value.map((e) => '[${e.time}] ${e.message}').join('\n');
  }

  static Color levelColor(CastidoLogLevel lvl, Color accent) {
    switch (lvl) {
      case CastidoLogLevel.success:
        return const Color(0xFF38EF7D);
      case CastidoLogLevel.warn:
        return const Color(0xFFFFB703);
      case CastidoLogLevel.error:
        return Colors.redAccent;
      case CastidoLogLevel.info:
        return accent;
    }
  }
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
  bool _copied = false;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyLogs() async {
    final txt = CastidoLogger.exportText();
    if (txt.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: txt));
    if (mounted) {
      setState(() => _copied = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copied = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    return Positioned(
      right: _right,
      bottom: _bottom,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 470,
          height: 235,
          decoration: BoxDecoration(
            color: const Color(0xE6060B16),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.accentColor.withOpacity(0.65),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.65),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            children: [
              MouseRegion(
                cursor: SystemMouseCursors.move,
                child: GestureDetector(
                  onPanUpdate: (d) {
                    setState(() {
                      _right = (_right - d.delta.dx).clamp(8.0, (screen.width - 480).clamp(8.0, 2000.0));
                      _bottom = (_bottom - d.delta.dy).clamp(8.0, (screen.height - 245).clamp(8.0, 2000.0));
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
                        Icon(Icons.drag_indicator_rounded, size: 15, color: widget.accentColor),
                        const SizedBox(width: 6),
                        const Text(
                          'LIVE LOGS (Drag anywhere)',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.9,
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: _copyLogs,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text(
                              _copied ? '✓ Copied' : 'Copy',
                              style: TextStyle(
                                color: _copied ? const Color(0xFF38EF7D) : widget.accentColor,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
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
                                  style: TextStyle(
                                    color: CastidoLogger.levelColor(e.level, widget.accentColor),
                                  ),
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
