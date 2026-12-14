import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import '../../core/services/pulse_math.dart';
import '../../core/theme/app_theme.dart';

/// The art's visualizer: the music's frequencies as a smooth shape mirrored
/// around a centre line, bass on the left, treble on the right. Kicks pump
/// the left, voices the middle, cymbals the right; quiet parts shrink.
class ScopePainter extends CustomPainter {
  final ValueListenable<PulseFrame> pulse;
  ScopePainter(this.pulse) : super(repaint: pulse);

  static final _fill = Paint()..color = AppTheme.primary.withValues(alpha: 0.22);
  static final _glow = Paint()
    ..color = AppTheme.primary.withValues(alpha: 0.5)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5
    ..strokeJoin = StrokeJoin.round
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
  static final _line = Paint()
    ..color = AppTheme.primary
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..strokeJoin = StrokeJoin.round;
  static final _axis = Paint()
    ..color = AppTheme.ink.withValues(alpha: 0.12)
    ..strokeWidth = 1;

  /// Smooth path through ([xs], mid ∓ [hs]) for one half; [down] mirrors it.
  static void _half(Path path, List<double> xs, List<double> hs, double mid, bool down) {
    double y(int i) => down ? mid + hs[i] : mid - hs[i];
    path.lineTo(xs[0], y(0));
    for (var i = 0; i < xs.length - 1; i++) {
      final cx = (xs[i] + xs[i + 1]) / 2;
      path.quadraticBezierTo(xs[i], y(i), cx, (y(i) + y(i + 1)) / 2);
    }
    path.lineTo(xs.last, y(xs.length - 1));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bands = pulse.value.bands;
    final mid = size.height / 2;
    final pad = size.width * 0.08;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), _axis);
    if (bands.isEmpty) return;

    final n = bands.length;
    final span = size.width - pad * 2;
    final amp = size.height * 0.4;
    final xs = [for (var i = 0; i < n; i++) pad + span * i / (n - 1)];
    // Taper the ends so the shape grows out of the centre line.
    final hs = [
      for (var i = 0; i < n; i++)
        bands[i] * amp * (i == 0 || i == n - 1 ? 0.3 : 1)
    ];

    final top = Path()..moveTo(0, mid);
    _half(top, xs, hs, mid, false);
    top.lineTo(size.width, mid);
    final bottom = Path()..moveTo(0, mid);
    _half(bottom, xs, hs, mid, true);
    bottom.lineTo(size.width, mid);

    final shape = Path()
      ..addPath(top, Offset.zero)
      ..addPath(bottom, Offset.zero);
    canvas.drawPath(top..close(), _fill);
    canvas.drawPath(bottom..close(), _fill);
    canvas.drawPath(shape, _glow);
    canvas.drawPath(shape, _line);
  }

  @override
  bool shouldRepaint(covariant ScopePainter old) => old.pulse != pulse;
}
