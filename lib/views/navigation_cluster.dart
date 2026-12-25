import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' as rendering show CustomPainterSemantics, SemanticsBuilderCallback;
import 'package:flutter/semantics.dart' as semantics show SemanticsProperties;

/// 240 x 220 design coordinates. Public for hit-testing regression tests.
String? navigationKeyAt(Offset point) {
  const center = Offset(120, 120);
  final d = point - center;
  final r = d.distance;
  final a = math.atan2(d.dy, d.dx);
  if (r <= 33) return 'Encoder press';
  if (r >= 38 && r <= 87) {
    if (d.dy.abs() >= d.dx.abs()) return d.dy < 0 ? 'Up' : 'Down';
    return d.dx < 0 ? 'Left' : 'Right';
  }
  if (r >= 92 && r <= 116 && d.dy <= 0) {
    if ((a + math.pi / 2).abs() < 0.035) return null;
    return d.dx < 0 ? 'Encoder CCW' : 'Encoder CW';
  }
  return null;
}

class NavigationCluster extends StatelessWidget {
  final bool enabled;
  final void Function(String) onKey;
  const NavigationCluster({super.key, required this.enabled, required this.onKey});

  Widget _bottomButton(String label, String tooltip, Widget child) => Expanded(
    child: Tooltip(message: tooltip, child: OutlinedButton(
      onPressed: enabled ? () => onKey(label) : null,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
        minimumSize: const Size(0, 44),
        side: const BorderSide(color: Color(0xff6a838b)),
        foregroundColor: const Color(0xffe0f5f2),
      ),
      child: child,
    )),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 232),
        child: AspectRatio(aspectRatio: 240 / 220, child: LayoutBuilder(
          builder: (context, constraints) => MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: !enabled ? null : (details) {
                final p = Offset(details.localPosition.dx * 240 / constraints.maxWidth,
                    details.localPosition.dy * 220 / constraints.maxHeight);
                final key = navigationKeyAt(p);
                if (key != null) onKey(key);
              },
              child: CustomPaint(painter: _NavigationPainter(enabled, onKey)),
            ),
          ),
        )),
      )),
      Row(children: [
        _bottomButton('Esc', 'Escape', const Text('Esc', style: TextStyle(fontSize: 14))),
        const SizedBox(width: 7),
        _bottomButton('Back', 'Backspace / Back', const Icon(Icons.backspace_outlined, size: 22)),
        const SizedBox(width: 7),
        _bottomButton('Enter', 'Enter', const Icon(Icons.check, size: 25)),
      ]),
    ],
  );
}

class _NavigationPainter extends CustomPainter {
  final bool enabled;
  final void Function(String) onKey;
  _NavigationPainter(this.enabled, this.onKey);
  static const c = Offset(120, 120);
  static const pi = math.pi;
  static const unit = pi / 180;

  Path _sector(double inner, double outer, double start, double end) {
    return Path()
      ..moveTo(c.dx + outer * math.cos(start), c.dy + outer * math.sin(start))
      ..arcTo(Rect.fromCircle(center: c, radius: outer), start, end - start, false)
      ..lineTo(c.dx + inner * math.cos(end), c.dy + inner * math.sin(end))
      ..arcTo(Rect.fromCircle(center: c, radius: inner), end, start - end, false)
      ..close();
  }

  void _shape(Canvas canvas, Path path, Color fill) {
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(path, Paint()..color = const Color(0xff68838c)..style = PaintingStyle.stroke..strokeWidth = 1.5);
  }

  void _arrowhead(Canvas canvas, Offset tip, Offset direction, Paint paint, {double length = 9, double wing = 6}) {
    final base = tip - direction * length;
    final side = Offset(-direction.dy, direction.dx) * wing;
    canvas.drawPath(Path()..moveTo(tip.dx, tip.dy)..lineTo((base + side).dx, (base + side).dy)
      ..moveTo(tip.dx, tip.dy)..lineTo((base - side).dx, (base - side).dy), paint);
  }

  void _arrow(Canvas canvas, double angle, Paint paint) {
    final direction = Offset.fromDirection(angle);
    final base = c + direction * 47;
    final tip = c + direction * 77;
    canvas.drawLine(base, tip, paint);
    _arrowhead(canvas, tip, direction, paint);
  }

  void _rotation(Canvas canvas, double start, double sweep, Paint paint) {
    const r = 104.0;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), start, sweep, false, paint);
    final end = start + sweep;
    final tangent = Offset.fromDirection(end + (sweep > 0 ? pi / 2 : -pi / 2));
    _arrowhead(canvas, c + Offset.fromDirection(end, r), tangent, paint, length: 9, wing: 5);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 240, size.height / 220);
    final fill = Color(enabled ? 0x88344d57 : 0x55304750);
    final rim = Color(enabled ? 0xa63c5962 : 0x55304750);
    final ink = Color(enabled ? 0xffe6f8f5 : 0xff70868b);
    final arrow = Paint()..color = ink..strokeWidth = 3.7..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke;
    for (final a in [-90.0, 0.0, 90.0, 180.0]) {
      _shape(canvas, _sector(38, 87, (a - 43) * unit, (a + 43) * unit), fill);
      _arrow(canvas, a * unit, arrow);
    }
    _shape(canvas, Path()..addOval(Rect.fromCircle(center: c, radius: 33)), Color(enabled ? 0xe050827d : 0x55304750));
    final label = TextPainter(
      text: TextSpan(text: 'OK', style: TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, c - Offset(label.width / 2, label.height / 2));
    _shape(canvas, _sector(92, 116, -178 * unit, -92 * unit), rim);
    _shape(canvas, _sector(92, 116, -88 * unit, -2 * unit), rim);
    _rotation(canvas, -108 * unit, -54 * unit, arrow);
    _rotation(canvas, -72 * unit, 54 * unit, arrow);
    canvas.restore();
  }

  @override
  rendering.SemanticsBuilderCallback get semanticsBuilder => (size) {
    final regions = <(String, String, Rect)>[
      ('Encoder CCW', 'Rotate left', const Rect.fromLTWH(20, 12, 88, 46)),
      ('Encoder CW', 'Rotate right', const Rect.fromLTWH(132, 12, 88, 46)),
      ('Up', 'Up', const Rect.fromLTWH(96, 42, 48, 45)),
      ('Left', 'Left', const Rect.fromLTWH(36, 96, 49, 48)),
      ('Encoder press', 'OK', const Rect.fromLTWH(87, 87, 66, 66)),
      ('Right', 'Right', const Rect.fromLTWH(155, 96, 49, 48)),
      ('Down', 'Down', const Rect.fromLTWH(96, 153, 48, 51)),
    ];
    return [
      for (final (key, label, rect) in regions)
        rendering.CustomPainterSemantics(
          rect: Rect.fromLTRB(rect.left * size.width / 240, rect.top * size.height / 220,
            rect.right * size.width / 240, rect.bottom * size.height / 220),
          properties: semantics.SemanticsProperties(label: label, button: true, enabled: enabled,
            onTap: enabled ? () => onKey(key) : null, textDirection: TextDirection.ltr),
        ),
    ];
  };

  @override
  bool shouldRepaint(covariant _NavigationPainter oldDelegate) => oldDelegate.enabled != enabled;
  @override
  bool shouldRebuildSemantics(covariant _NavigationPainter oldDelegate) => oldDelegate.enabled != enabled || oldDelegate.onKey != onKey;
}
