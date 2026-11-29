// lib/widgets/components/zen_loading_indicator.dart
import 'dart:math' as math;
import 'package:flutter/widgets.dart';

/// A lightweight, Material-free circular loading indicator built purely with
/// `package:flutter/widgets.dart`.
///
/// Used as the default loading fallback in [ZenRoute], [ZenQueryBuilder], and
/// [ZenStreamQueryBuilder] so Zenify has zero dependency on `material.dart`.
class ZenLoadingIndicator extends StatefulWidget {
  /// Diameter of the indicator in logical pixels.
  final double size;

  /// Width of the indicator stroke in logical pixels.
  final double strokeWidth;

  /// Color of the animated arc.
  final Color color;

  const ZenLoadingIndicator({
    super.key,
    this.size = 36.0,
    this.strokeWidth = 3.5,
    this.color = const Color(0xFF2196F3),
  });

  @override
  State<ZenLoadingIndicator> createState() => _ZenLoadingIndicatorState();
}

class _ZenLoadingIndicatorState extends State<ZenLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return CustomPaint(
                painter: _ZenSpinnerPainter(
                  progress: _controller.value,
                  color: widget.color,
                  strokeWidth: widget.strokeWidth,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ZenSpinnerPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;

  const _ZenSpinnerPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final rect = Offset.zero & size;
    final startAngle = progress * 2 * math.pi;
    const sweepAngle = math.pi * 1.4;
    canvas.drawArc(
      rect.deflate(strokeWidth / 2),
      startAngle,
      sweepAngle,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ZenSpinnerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth;
}
