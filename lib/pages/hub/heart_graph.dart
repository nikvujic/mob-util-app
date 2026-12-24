import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/heart_stats.dart';
import 'package:the_app/pages/hub/heart.dart';

/// [stats] over time: a blood pressure as a bar from its lower to its
/// upper number, pulses as dots on a line, each in its band's colour.
/// Behind, faint: for blood pressure, where each number is normal; for
/// pulse, the bands. A tap (or a finger along it) picks the nearest point.
class HeartGraph extends StatelessWidget {
  final HeartStats stats;
  final List<HeartPoint> points;
  final int? picked;
  final ValueChanged<int> onPick;

  const HeartGraph({
    super.key,
    required this.stats,
    required this.points,
    required this.picked,
    required this.onPick,
  });

  static const _left = 30.0, _right = 6.0;

  void _pick(double dx, double width) {
    final x = (dx - _left) / (width - _left - _right) * stats.days;
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((points[i].x - x).abs() < (points[best].x - x).abs()) best = i;
    }
    if (best != picked) onPick(best);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${stats.kind.label} graph, '
            '${countOf(points.length, 'point', 'points')}, '
            'average ${stats.average?.text}',
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            key: const Key('heartGraph'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
            onHorizontalDragUpdate: (d) =>
                _pick(d.localPosition.dx, box.maxWidth),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(box.maxWidth, 210),
                painter: _GraphPainter(
                  stats: stats,
                  points: points,
                  picked: picked,
                  colors: context.colors,
                  font: DefaultTextStyle.of(context).style,
                ),
              ),
            ),
          ),
        ),
      );
}

class _GraphPainter extends CustomPainter {
  final HeartStats stats;
  final List<HeartPoint> points;
  final int? picked;
  final AppPalette colors;
  final TextStyle font;

  _GraphPainter({
    required this.stats,
    required this.points,
    required this.picked,
    required this.colors,
    required this.font,
  });

  TextPainter _text(String text) => TextPainter(
        text: TextSpan(
          text: text,
          style: font.merge(TextStyle(color: colors.textMuted, fontSize: 11)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final pressure = stats.kind == HeartKind.pressure;
    final plot = Rect.fromLTRB(
        HeartGraph._left, 8, size.width - HeartGraph._right, size.height - 22);

    // The scale: what's usual, and wider for what isn't.
    var low = pressure ? 60 : 40, high = pressure ? 140 : 120;
    for (final p in points) {
      low = math.min(low, (p.value.lower ?? p.value.value) - 4);
      high = math.max(high, p.value.value + 4);
    }
    final every = high - low > 140 ? 40 : 20;
    low = (low / every).floor() * every;
    high = (high / every).ceil() * every;
    double y(num v) =>
        plot.bottom - plot.height * ((v - low) / (high - low)).clamp(0.0, 1.0);
    double x(double days) => plot.left + plot.width * days / stats.days;

    void band(int from, int to, HeartLevel level) => canvas.drawRect(
          Rect.fromLTRB(plot.left, y(to), plot.right, y(from)),
          Paint()..color = level.colour.withValues(alpha: 0.12),
        );
    if (pressure) {
      band(60, 80, HeartLevel.normal);
      band(90, 120, HeartLevel.normal);
    } else {
      band(low, 50, HeartLevel.low);
      band(50, 100, HeartLevel.normal);
      band(100, 120, HeartLevel.raised);
      band(120, high, HeartLevel.high);
    }

    final hairline = Paint()
      ..color = colors.divider
      ..strokeWidth = 1;
    for (var v = low; v <= high; v += every) {
      canvas.drawLine(
          Offset(plot.left, y(v)), Offset(plot.right, y(v)), hairline);
      final label = _text('$v');
      label.paint(
          canvas, Offset(plot.left - 6 - label.width, y(v) - label.height / 2));
      label.dispose();
    }
    _dates(canvas, plot, x);

    if (picked case final i? when i < points.length) {
      canvas.drawLine(
        Offset(x(points[i].x), plot.top),
        Offset(x(points[i].x), plot.bottom),
        Paint()
          ..color = colors.textSecondary
          ..strokeWidth = 1.5,
      );
    }
    // Thinner the closer they stand.
    final room = plot.width / math.max(points.length, 1);
    if (pressure) {
      final width = (room * 0.6).clamp(2.5, 8.0);
      for (final p in points) {
        final at = x(p.x);
        final bar = RRect.fromRectAndRadius(
          Rect.fromLTRB(at - width / 2, y(p.value.value), at + width / 2,
              y(p.value.lower!)),
          Radius.circular(width / 2),
        );
        // A gap in the card's colour where two meet.
        canvas.drawRRect(bar.inflate(1), Paint()..color = colors.card);
        canvas.drawRRect(bar, Paint()..color = p.value.band.level.colour);
      }
    } else {
      final line = Path();
      for (final (i, p) in points.indexed) {
        final o = Offset(x(p.x), y(p.value.value));
        i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = colors.textMuted,
      );
      final radius = (room * 0.4).clamp(2.5, 4.5);
      for (final p in points) {
        final o = Offset(x(p.x), y(p.value.value));
        canvas.drawCircle(o, radius + 1.5, Paint()..color = colors.card);
        canvas.drawCircle(
            o, radius, Paint()..color = p.value.band.level.colour);
      }
    }
  }

  /// Under it: a letter per day of a week, else a few dates.
  void _dates(Canvas canvas, Rect plot, double Function(double) x) {
    void label(String text, double at) {
      final painter = _text(text);
      final left = (at - painter.width / 2)
          .clamp(plot.left, math.max(plot.left, plot.right - painter.width))
          .toDouble();
      painter.paint(canvas, Offset(left, plot.bottom + 5));
      painter.dispose();
    }

    if (stats.days <= 7) {
      for (var i = 0; i < stats.days; i++) {
        label(
            weekdayShort(addDays(stats.start, i)).substring(0, 1), x(i + 0.5));
      }
      return;
    }
    const count = 4;
    for (var i = 0; i < count; i++) {
      final day = (stats.days - 1) * i ~/ (count - 1);
      final date = addDays(stats.start, day);
      label(
        stats.days > 300
            ? '${monthShort(date.month)} ${date.year}'
            : '${date.day} ${monthShort(date.month)}',
        x(day + 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) => true;
}
