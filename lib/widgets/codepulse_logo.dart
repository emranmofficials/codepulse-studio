import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';

/// Geometric CodePulse Studio brand mark rendered on Canvas with RepaintBoundary.
class CodePulseLogo extends StatelessWidget {
  const CodePulseLogo({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CodePulseLogoPainter(
            bracketLeft: scheme.primary,
            bracketRight: pulse.emeraldSuccess,
            pulseWave: pulse.cyanTelemetry,
            bgColor: scheme.surfaceContainerHigh,
          ),
        ),
      ),
    );
  }
}

class _CodePulseLogoPainter extends CustomPainter {
  const _CodePulseLogoPainter({
    required this.bracketLeft,
    required this.bracketRight,
    required this.pulseWave,
    required this.bgColor,
  });

  final Color bracketLeft;
  final Color bracketRight;
  final Color pulseWave;
  final Color bgColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bgPaint = Paint()..color = bgColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.26)),
      bgPaint,
    );

    final stroke = w * 0.085;
    final leftPaint = Paint()
      ..color = bracketLeft
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final leftPath = Path()
      ..moveTo(w * 0.34, h * 0.28)
      ..lineTo(w * 0.18, h * 0.50)
      ..lineTo(w * 0.34, h * 0.72);
    canvas.drawPath(leftPath, leftPaint);

    final rightPaint = Paint()
      ..color = bracketRight
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final rightPath = Path()
      ..moveTo(w * 0.66, h * 0.28)
      ..lineTo(w * 0.82, h * 0.50)
      ..lineTo(w * 0.66, h * 0.72);
    canvas.drawPath(rightPath, rightPaint);

    final wavePaint = Paint()
      ..color = pulseWave
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final wavePath = Path()
      ..moveTo(w * 0.34, h * 0.50)
      ..lineTo(w * 0.42, h * 0.50)
      ..lineTo(w * 0.47, h * 0.34)
      ..lineTo(w * 0.54, h * 0.66)
      ..lineTo(w * 0.59, h * 0.50)
      ..lineTo(w * 0.66, h * 0.50);
    canvas.drawPath(wavePath, wavePaint);
  }

  @override
  bool shouldRepaint(covariant _CodePulseLogoPainter oldDelegate) {
    return oldDelegate.bracketLeft != bracketLeft ||
        oldDelegate.bracketRight != bracketRight ||
        oldDelegate.pulseWave != pulseWave ||
        oldDelegate.bgColor != bgColor;
  }
}
