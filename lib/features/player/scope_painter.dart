import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../../core/services/pulse_math.dart';
import '../../core/theme/app_theme.dart';

/// The art's visualizer: a meter of segmented bars, bass on the left and
/// treble on the right. Bars jump on beats and new notes, fall with gravity,
/// and a cyan cap marks each bar's recent peak.
class ScopePainter extends CustomPainter {
  final ValueListenable<PulseFrame> pulse;
  ScopePainter(this.pulse) : super(repaint: pulse);

  static const _segments = 18;
  static final _lit = Paint()..color = AppTheme.primary;
  static final _hot = Paint()..color = AppTheme.yellow;
  static final _dim = Paint()..color = AppTheme.primary.withValues(alpha: 0.08);
  static final _cap = Paint()..color = AppTheme.cyan;
  static final _glow = Paint()
    ..color = AppTheme.primary.withValues(alpha: 0.35)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

  @override
  void paint(Canvas canvas, Size size) {
    final f = pulse.value;
    final bands = f.bands;
    if (bands.isEmpty) return;
    final n = bands.length;
    final padX = size.width * 0.08;
    final padTop = size.height * 0.16;
    final padBottom = size.height * 0.1;
    final slot = (size.width - padX * 2) / n;
    final barW = slot * 0.68;
    final area = size.height - padTop - padBottom;
    final seg = area / _segments;
    final segH = max(1.5, seg * 0.7);
    final bottom = size.height - padBottom;

    for (var i = 0; i < n; i++) {
      final x = padX + i * slot + (slot - barW) / 2;
      final lit = (bands[i].clamp(0.0, 1.0) * _segments).round();
      // Soft glow behind the lit part of the bar.
      if (lit > 0) {
        canvas.drawRect(
            Rect.fromLTWH(x - 2, bottom - lit * seg, barW + 4, lit * seg), _glow);
      }
      for (var s = 0; s < _segments; s++) {
        final y = bottom - (s + 1) * seg + (seg - segH);
        final paint = s >= lit
            ? _dim
            : (s >= _segments - 3 ? _hot : _lit);
        canvas.drawRect(Rect.fromLTWH(x, y, barW, segH), paint);
      }
      if (i < f.caps.length && f.caps[i] > 0.02) {
        final capY = bottom - f.caps[i].clamp(0.0, 1.0) * area - 3;
        canvas.drawRect(Rect.fromLTWH(x, capY, barW, 2), _cap);
      }
    }
  }

  @override
  bool shouldRepaint(covariant ScopePainter old) => old.pulse != pulse;
}
