import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/cupertino.dart';

class NotchWaveformWidget extends StatefulWidget {
  const NotchWaveformWidget({
    super.key,
    this.isPlaying = false,
    this.barCount = 4,
    this.barWidth = 2.5,
    this.barSpacing = 2.0,
    this.maxHeight = 14.0,
    this.minHeight = 4.0,
    this.color = const Color(0xFF1ED760), // Spotify green
  });

  final bool isPlaying;
  final int barCount;
  final double barWidth;
  final double barSpacing;
  final double maxHeight;
  final double minHeight;
  final Color color;

  @override
  State<NotchWaveformWidget> createState() => _NotchWaveformWidgetState();
}

class _NotchWaveformWidgetState extends State<NotchWaveformWidget>
    with WidgetsBindingObserver {
  static const _frameInterval = Duration(milliseconds: 66);

  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant NotchWaveformWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      _syncAnimation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncAnimation();
  }

  void _syncAnimation() {
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    final isAppVisible =
        lifecycleState == null ||
        lifecycleState == AppLifecycleState.resumed ||
        lifecycleState == AppLifecycleState.inactive;
    if (!widget.isPlaying || !isAppVisible) {
      _timer?.cancel();
      _timer = null;
      if (!widget.isPlaying) _phase.value = 0.2;
      return;
    }
    if (_timer?.isActive ?? false) return;
    _timer = Timer.periodic(_frameInterval, (_) {
      _phase.value = (_phase.value + _frameInterval.inMilliseconds / 1000) % 1;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isPlaying) {
      return const SizedBox.shrink();
    }

    final totalWidth =
        widget.barCount * widget.barWidth +
        (widget.barCount - 1) * widget.barSpacing;

    return RepaintBoundary(
      child: SizedBox(
        width: totalWidth,
        height: widget.maxHeight,
        child: CustomPaint(
          painter: _WaveformPainter(
            animation: _phase,
            barCount: widget.barCount,
            barWidth: widget.barWidth,
            barSpacing: widget.barSpacing,
            maxHeight: widget.maxHeight,
            minHeight: widget.minHeight,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.animation,
    required this.barCount,
    required this.barWidth,
    required this.barSpacing,
    required this.maxHeight,
    required this.minHeight,
    required this.color,
  }) : super(repaint: animation);

  final ValueNotifier<double> animation;
  final int barCount;
  final double barWidth;
  final double barSpacing;
  final double maxHeight;
  final double minHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true
      ..style = PaintingStyle.fill;

    final t = animation.value * math.pi * 2;
    final radius = Radius.circular(barWidth / 2);

    for (int i = 0; i < barCount; i++) {
      final phase = (i / barCount) * math.pi * 2;
      final wave =
          (math.sin(t + phase).abs() * 0.7 +
                  math.sin(t * 1.5 + phase * 0.5).abs() * 0.3)
              .clamp(0.1, 1.0);
      final h = minHeight + (maxHeight - minHeight) * wave;
      final left = i * (barWidth + barSpacing);
      final top = (size.height - h) / 2.0;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, barWidth, h),
        radius,
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.barCount != barCount ||
        oldDelegate.barWidth != barWidth ||
        oldDelegate.barSpacing != barSpacing ||
        oldDelegate.maxHeight != maxHeight ||
        oldDelegate.minHeight != minHeight;
  }
}
