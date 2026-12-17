import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'castido_logger.dart';

Path buildCastidoCustomShapePath(
  Size size, {
  required String shape,
  double radius = 16.0,
  int sides = 6,
  int starPoints = 5,
  double innerRatio = 0.45,
  List<Offset>? customPoints,
}) {
  final w = size.width;
  final h = size.height;
  final path = Path();

  switch (shape.toLowerCase()) {
    case 'circle':
      path.addOval(Rect.fromLTWH(0, 0, w, h));
      return path;

    case 'pill':
    case 'capsule':
      final r = math.min(w, h) / 2.0;
      path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(r)));
      return path;

    case 'diamond':
      path.moveTo(w * 0.5, 0);
      path.lineTo(w, h * 0.5);
      path.lineTo(w * 0.5, h);
      path.lineTo(0, h * 0.5);
      path.close();
      return path;

    case 'triangle':
      path.moveTo(w * 0.5, 0);
      path.lineTo(w, h);
      path.lineTo(0, h);
      path.close();
      return path;

    case 'hexagon':
    case 'polygon':
      final int n = sides < 3 ? 6 : sides;
      final cx = w / 2.0;
      final cy = h / 2.0;
      final rx = w / 2.0;
      final ry = h / 2.0;
      for (int i = 0; i < n; i++) {
        final angle = (-math.pi / 2.0) + (2.0 * math.pi * i / n);
        final px = cx + rx * math.cos(angle);
        final py = cy + ry * math.sin(angle);
        if (i == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }
      path.close();
      return path;

    case 'star':
      final int pts = starPoints < 3 ? 5 : starPoints;
      final int total = pts * 2;
      final cx = w / 2.0;
      final cy = h / 2.0;
      final rx = w / 2.0;
      final ry = h / 2.0;
      for (int i = 0; i < total; i++) {
        final factor = i.isEven ? 1.0 : innerRatio.clamp(0.15, 0.9);
        final angle = (-math.pi / 2.0) + (math.pi * i / pts);
        final px = cx + (rx * factor) * math.cos(angle);
        final py = cy + (ry * factor) * math.sin(angle);
        if (i == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }
      path.close();
      return path;

    case 'custom':
      if (customPoints != null && customPoints.length >= 3) {
        for (int i = 0; i < customPoints.length; i++) {
          final px = customPoints[i].dx * w;
          final py = customPoints[i].dy * h;
          if (i == 0) {
            path.moveTo(px, py);
          } else {
            path.lineTo(px, py);
          }
        }
        path.close();
        return path;
      }
      path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(radius)));
      return path;

    case 'rectangle':
      path.addRect(Rect.fromLTWH(0, 0, w, h));
      return path;

    case 'rounded':
    default:
      path.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), Radius.circular(radius)));
      return path;
  }
}

class _CastidoShapeClipper extends CustomClipper<Path> {
  final String shape;
  final double radius;
  final int sides;
  final int starPoints;
  final double innerRatio;
  final List<Offset>? customPoints;

  _CastidoShapeClipper({
    required this.shape,
    required this.radius,
    required this.sides,
    required this.starPoints,
    required this.innerRatio,
    this.customPoints,
  });

  @override
  Path getClip(Size size) {
    return buildCastidoCustomShapePath(
      size,
      shape: shape,
      radius: radius,
      sides: sides,
      starPoints: starPoints,
      innerRatio: innerRatio,
      customPoints: customPoints,
    );
  }

  @override
  bool shouldReclip(covariant _CastidoShapeClipper old) {
    return old.shape != shape ||
        old.radius != radius ||
        old.sides != sides ||
        old.starPoints != starPoints ||
        old.innerRatio != innerRatio ||
        old.customPoints != customPoints;
  }
}

class _CastidoShapeBorderPainter extends CustomPainter {
  final String shape;
  final double radius;
  final int sides;
  final int starPoints;
  final double innerRatio;
  final List<Offset>? customPoints;
  final Color borderColor;
  final double borderWidth;

  _CastidoShapeBorderPainter({
    required this.shape,
    required this.radius,
    required this.sides,
    required this.starPoints,
    required this.innerRatio,
    this.customPoints,
    required this.borderColor,
    required this.borderWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (borderWidth <= 0) return;
    final path = buildCastidoCustomShapePath(
      size,
      shape: shape,
      radius: radius,
      sides: sides,
      starPoints: starPoints,
      innerRatio: innerRatio,
      customPoints: customPoints,
    );
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CastidoShapeBorderPainter old) {
    return old.borderColor != borderColor ||
        old.borderWidth != borderWidth ||
        old.shape != shape ||
        old.radius != radius;
  }
}

class CastidoVideoSurface extends StatefulWidget {
  final String source;
  final bool muted;
  final bool loop;
  final double volume;
  final double opacity;
  final BoxFit fit;
  final String shape;
  final double radius;
  final int sides;
  final int starPoints;
  final double innerRatio;
  final List<Offset>? customPoints;
  final Color? borderColor;
  final double borderWidth;
  final bool hwAccel;
  final bool paused;

  const CastidoVideoSurface({
    super.key,
    required this.source,
    this.muted = true,
    this.loop = true,
    this.volume = 1.0,
    this.opacity = 1.0,
    this.fit = BoxFit.cover,
    this.shape = 'rectangle',
    this.radius = 16.0,
    this.sides = 6,
    this.starPoints = 5,
    this.innerRatio = 0.45,
    this.customPoints,
    this.borderColor,
    this.borderWidth = 0.0,
    this.hwAccel = false,
    this.paused = false,
  });

  @override
  State<CastidoVideoSurface> createState() => _CastidoVideoSurfaceState();
}

class _CastidoVideoSurfaceState extends State<CastidoVideoSurface> with WidgetsBindingObserver {
  late final Player _player;
  late final VideoController _controller;
  bool _isHidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _player = Player();
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: widget.hwAccel,
        hwdec: widget.hwAccel ? 'auto-safe' : 'no',
      ),
    );
    _configureAndOpen();
  }

  Future<void> _configureAndOpen() async {
    try {
      await _player.setPlaylistMode(widget.loop ? PlaylistMode.single : PlaylistMode.none);
      await _player.setVolume(widget.muted ? 0.0 : (widget.volume * 100.0).clamp(0.0, 100.0));
      if (widget.source.isNotEmpty) {
        await _player.open(Media(widget.source), play: !widget.paused);
        CastidoLogger.info('Video Playing (hwAccel=${widget.hwAccel}): ${widget.source}');
      }
    } catch (e) {
      CastidoLogger.error('Video Error: $e');
    }
  }

  @override
  void didUpdateWidget(covariant CastidoVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _configureAndOpen();
    } else {
      if (oldWidget.muted != widget.muted || oldWidget.volume != widget.volume) {
        _player.setVolume(widget.muted ? 0.0 : (widget.volume * 100.0).clamp(0.0, 100.0));
      }
      if (oldWidget.loop != widget.loop) {
        _player.setPlaylistMode(widget.loop ? PlaylistMode.single : PlaylistMode.none);
      }
      if (oldWidget.paused != widget.paused) {
        if (widget.paused || _isHidden) {
          _player.pause();
        } else {
          _player.play();
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hidden = (state == AppLifecycleState.hidden || state == AppLifecycleState.paused);
    if (hidden != _isHidden) {
      _isHidden = hidden;
      if (hidden) {
        _player.pause();
      } else if (!widget.paused) {
        _player.play();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget video = Video(
      controller: _controller,
      controls: (state) => const SizedBox.shrink(),
      fit: widget.fit,
      fill: Colors.transparent,
      pauseUponEnteringBackgroundMode: false,
      resumeUponEnteringForegroundMode: false,
    );

    if (widget.borderColor != null && widget.borderWidth > 0) {
      video = CustomPaint(
        foregroundPainter: _CastidoShapeBorderPainter(
          shape: widget.shape,
          radius: widget.radius,
          sides: widget.sides,
          starPoints: widget.starPoints,
          innerRatio: widget.innerRatio,
          customPoints: widget.customPoints,
          borderColor: widget.borderColor!,
          borderWidth: widget.borderWidth,
        ),
        child: video,
      );
    }

    return Opacity(
      opacity: widget.opacity.clamp(0.0, 1.0),
      child: ClipPath(
        clipper: _CastidoShapeClipper(
          shape: widget.shape,
          radius: widget.radius,
          sides: widget.sides,
          starPoints: widget.starPoints,
          innerRatio: widget.innerRatio,
          customPoints: widget.customPoints,
        ),
        child: video,
      ),
    );
  }
}
