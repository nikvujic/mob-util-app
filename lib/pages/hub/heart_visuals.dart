import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:the_app/core/heart_beat.dart';
import 'package:the_app/core/theme.dart';

/// A heart beating [pulse] times a minute, in [colour]. Still with the
/// phone's animations off.
class BeatingHeart extends StatefulWidget {
  final int pulse;
  final Color colour;

  const BeatingHeart({super.key, required this.pulse, required this.colour});

  @override
  State<BeatingHeart> createState() => BeatingHeartState();
}

class BeatingHeartState extends State<BeatingHeart>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final _phase = ValueNotifier<double>(0);

  /// Whole beats so far.
  int beats = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) {
      _ticker.stop();
      _phase.value = 0;
    } else if (!still && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Carried on from where it is, so a pulse changed doesn't make it jump.
  void _tick(Duration elapsed) {
    final since =
        (elapsed - _last).inMicroseconds / Duration.microsecondsPerMinute;
    _last = elapsed;
    final next = _phase.value + since * widget.pulse;
    beats += next.floor();
    _phase.value = next % 1.0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: ValueListenableBuilder(
            valueListenable: _phase,
            builder: (context, phase, child) => Transform.scale(
              scale: 0.84 + 0.16 * beatAt(phase),
              child: child,
            ),
            child: Icon(Icons.favorite, size: 84, color: widget.colour),
          ),
        ),
      );
}

/// A blood pressure on a cuff gauge: entered, it's pumped up and let down
/// as a real reading ([CuffReading]), leaving the stretch between the two
/// numbers lit in [colour]; a tap plays it again. One already there
/// ([play] false), or with the phone's animations off, shows as read.
class CuffGauge extends StatefulWidget {
  final int upper;
  final int lower;
  final int? pulse;
  final Color colour;
  final bool play;

  const CuffGauge({
    super.key,
    required this.upper,
    required this.lower,
    required this.pulse,
    required this.colour,
    required this.play,
  });

  @override
  State<CuffGauge> createState() => CuffGaugeState();
}

class CuffGaugeState extends State<CuffGauge>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
        vsync: this, duration: CuffReading.duration, value: 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else if (!_started && widget.play) {
      controller.forward(from: 0);
    }
    _started = true;
  }

  @override
  void didUpdateWidget(CuffGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.upper != widget.upper || oldWidget.lower != widget.lower) {
      _play();
    }
  }

  void _play() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    controller.forward(from: 0);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Show the reading again',
        excludeSemantics: true,
        onTap: _play,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _play,
          child: RepaintBoundary(
            child: CustomPaint(
              size: const Size(176, 142),
              painter: _GaugePainter(
                animation: controller,
                reading: CuffReading(
                  upper: widget.upper,
                  lower: widget.lower,
                  pulse: widget.pulse,
                ),
                colour: widget.colour,
                colors: context.colors,
                font: DefaultTextStyle.of(context).style,
              ),
            ),
          ),
        ),
      );
}

class _GaugePainter extends CustomPainter {
  final Animation<double> animation;
  final CuffReading reading;
  final Color colour;
  final AppPalette colors;
  final TextStyle font;

  _GaugePainter({
    required this.animation,
    required this.reading,
    required this.colour,
    required this.colors,
    required this.font,
  }) : super(repaint: animation);

  /// From the lower left, round the top, to the lower right.
  static const _start = 150 * math.pi / 180, _sweep = 240 * math.pi / 180;

  void _text(Canvas canvas, String text, Offset centre, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: font.merge(style)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
        canvas, centre - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, 84);
    const radius = 74.0;
    final dial = reading.dial;
    double angle(double v) => _start + _sweep * (v / dial).clamp(0.0, 1.0);
    Offset out(double a, double r) =>
        centre + Offset(math.cos(a), math.sin(a)) * r;
    final ring = Rect.fromCircle(center: centre, radius: radius);
    final band = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(ring, _start, _sweep, false, band..color = colors.divider);

    final now = reading.at(animation.value);
    if (now.lit case final lit?) {
      final from = angle(lit), to = angle(reading.upper.toDouble());
      canvas.drawArc(ring, from, to - from, false, band..color = colour);
    }

    final tick = Paint()
      ..color = colors.textMuted
      ..strokeWidth = 1.5;
    for (var v = 0; v <= dial; v += 20) {
      final a = angle(v.toDouble());
      final named = v % 40 == 0;
      canvas.drawLine(
          out(a, radius - 9), out(a, radius - (named ? 15 : 12)), tick);
      if (named) {
        _text(canvas, '$v', out(a, radius - 25),
            TextStyle(color: colors.textMuted, fontSize: 10));
      }
    }

    final a = angle(now.needle);
    canvas.drawLine(
      out(a + math.pi, 10),
      out(a, radius - 14),
      Paint()
        ..color = colors.textPrimary
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(centre, 5, Paint()..color = colors.textPrimary);
    // What it's at while it moves; read, the two numbers.
    _text(
      canvas,
      animation.value < 1
          ? '${now.needle.round()}'
          : '${reading.upper}/${reading.lower}',
      Offset(centre.dx, centre.dy + 40),
      TextStyle(
        color: animation.value < 1 ? colors.textSecondary : colour,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.reading.upper != reading.upper ||
      old.reading.lower != reading.lower ||
      old.reading.pulse != reading.pulse ||
      old.colour != colour ||
      old.colors != colors;
}
