import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Maps [t] from the window [a]..[b] onto 0..1 (clamped).
double seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

/// A tapered brush stroke, like the swoosh under "Serve" in the logo: a crescent
/// from [start] to [end] whose centre line bends through [control] (a
/// quadratic control point) and which is [thickness] wide at its middle and
/// comes to a point at both ends.
Path brushStroke(Offset start, Offset control, Offset end, double thickness) {
  final chord = end - start;
  final n = Offset(-chord.dy, chord.dx) / chord.distance;
  final a = control + n * thickness;
  final b = control - n * thickness;
  return Path()
    ..moveTo(start.dx, start.dy)
    ..quadraticBezierTo(a.dx, a.dy, end.dx, end.dy)
    ..quadraticBezierTo(b.dx, b.dy, start.dx, start.dy)
    ..close();
}

/// The four-point sparkle from the logo: a little taller than it is wide,
/// with pinched, concave sides.
Path sparklePath(Offset c, double r) {
  final rx = r * 0.78;
  final k = r * 0.14;
  return Path()
    ..moveTo(c.dx, c.dy - r)
    ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + rx, c.dy)
    ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
    ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - rx, c.dy)
    ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
    ..close();
}

/// Paints a sparkle that pulses with [loop] (0..1, repeating). [phase]
/// staggers neighbouring sparkles; [visible] fades and grows it in.
void paintSparkle(
  Canvas canvas,
  Offset c,
  double r,
  Color color, {
  double loop = 0,
  double phase = 0,
  double visible = 1,
}) {
  if (visible <= 0) return;
  final pulse = 0.82 + 0.18 * math.sin(2 * math.pi * (loop + phase));
  final grow = Curves.easeOutBack.transform(visible);
  canvas.drawPath(
    sparklePath(c, r * pulse * grow),
    Paint()..color = color.withValues(alpha: color.a * visible.clamp(0.0, 1.0)),
  );
}
