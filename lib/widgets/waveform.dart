import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Draws peaks as rounded bars. Positions (sel, markers, playhead) are fractions 0..1.
class WavePainter extends CustomPainter {
  final List<double> peaks;
  final double? selStart, selEnd;
  final bool invertSel; // highlight outside the selection (remove-middle mode)
  final List<double> markers;
  final double? playhead;
  final Color active, inactive;
  final List<Color>? segmentColors; // colours per segment between markers
  final double barWidth;

  WavePainter({
    required this.peaks,
    this.selStart,
    this.selEnd,
    this.invertSel = false,
    this.markers = const [],
    this.playhead,
    this.active = C.accent,
    this.inactive = const Color(0xFF4B5260),
    this.segmentColors,
    this.barWidth = 3,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final step = barWidth + 1.5;
    final bars = math.max(1, (size.width / step).floor());
    final p = Paint()..strokeCap = StrokeCap.round;
    final mid = size.height / 2;
    final sortedMarkers = [...markers]..sort();
    for (int i = 0; i < bars; i++) {
      final f = (i + 0.5) / bars;
      final idx = math.min(peaks.length - 1, (f * peaks.length).floor());
      final h = math.max(2.0, peaks[idx] * (size.height - 4));
      Color c = inactive;
      if (segmentColors != null && segmentColors!.isNotEmpty) {
        int seg = sortedMarkers.where((m) => m < f).length;
        c = segmentColors![seg % segmentColors!.length];
      } else if (selStart != null && selEnd != null) {
        final inside = f >= selStart! && f <= selEnd!;
        c = (inside != invertSel) ? active : inactive;
      } else if (selStart == null) {
        c = active;
      }
      p.color = c;
      final x = i * step + barWidth / 2;
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x - barWidth / 2, mid - h / 2, barWidth, h), const Radius.circular(2)),
          p);
    }
    if (selStart != null && selEnd != null) {
      final l = selStart! * size.width, r = selEnd! * size.width;
      final box = Paint()
        ..color = active
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(l, -6, r, size.height + 6), const Radius.circular(8)), box);
      final fill = Paint()..color = active.withValues(alpha: 0.07);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(l, -6, r, size.height + 6), const Radius.circular(8)), fill);
      final handle = Paint()..color = active;
      for (final x in [l, r]) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, mid), width: 14, height: 44), const Radius.circular(5)),
            handle);
      }
    }
    final mk = Paint()
      ..color = C.teal
      ..strokeWidth = 2;
    for (final m in sortedMarkers) {
      final x = m * size.width;
      canvas.drawLine(Offset(x, -8), Offset(x, size.height + 8), mk);
    }
    if (playhead != null) {
      final x = playhead!.clamp(0.0, 1.0) * size.width;
      canvas.drawLine(Offset(x, -12), Offset(x, size.height + 12), Paint()
        ..color = Colors.white
        ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant WavePainter o) => true;
}

class WaveLoading extends StatelessWidget {
  final double height;
  const WaveLoading({super.key, this.height = 140});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: const Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: C.accent)),
          SizedBox(height: 10),
          Text('Reading audio…', style: TextStyle(color: C.muted, fontSize: 13)),
        ])),
      );
}
