import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// شريط الكليم الليبي: نمط هندسي يفصل رأس الشاشة عن المحتوى.
class KilimBand extends StatelessWidget {
  const KilimBand({super.key, this.height = 22});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _KilimPainter(context.gc)),
    );
  }
}

class _KilimPainter extends CustomPainter {
  _KilimPainter(this.c);

  final GposColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = c.barDark;
    canvas.drawRect(Offset.zero & size, background);

    final goldPaint = Paint()..color = c.gold;
    final clayPaint = Paint()..color = c.accent;

    const step = 26.0;
    final midY = size.height / 2;
    for (var x = -step; x < size.width + step; x += step) {
      final path = Path()
        ..moveTo(x, midY)
        ..lineTo(x + step / 2, midY - size.height * 0.32)
        ..lineTo(x + step, midY)
        ..lineTo(x + step / 2, midY + size.height * 0.32)
        ..close();
      canvas.drawPath(path, goldPaint);

      canvas.drawCircle(Offset(x + step / 2, midY), size.height * 0.11, clayPaint);
    }

    final border = Paint()
      ..color = c.gold
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), border);
  }

  @override
  bool shouldRepaint(covariant _KilimPainter oldDelegate) => oldDelegate.c != c;
}
