import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/date_entry.dart';
import 'package:the_app/pages/hub/dates.dart';

/// Birthdays & dates on a month calendar (it goes forward
/// too): weeks as rows, Monday first, each day a rounded square, as
/// Medicine's but smaller. One with dates is in their colours
/// ([DateMarkPainter]), today outlined, the picked day ringed. A year back
/// and a year ahead; it opens on this month.
class DatesCalendar extends StatefulWidget {
  final DateBook book;
  final DateTime today;
  final DateTime? picked;
  final ValueChanged<DateTime> onDay;

  const DatesCalendar({
    super.key,
    required this.book,
    required this.today,
    required this.picked,
    required this.onDay,
  });

  /// Months before this one, and after it.
  static const reach = 12;

  static const cell = 36.0;
  static const gap = 4.0;
  static const row = cell + gap;

  /// Six weeks fit any month.
  static const height = 24 + 6 * row;

  @override
  State<DatesCalendar> createState() => _DatesCalendarState();
}

class _DatesCalendarState extends State<DatesCalendar> {
  final _pages = PageController(initialPage: DatesCalendar.reach);
  int _page = DatesCalendar.reach;

  DateTime _monthOf(int page) => DateTime(
      widget.today.year, widget.today.month + page - DatesCalendar.reach);

  void _go(int page) => _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const last = 2 * DatesCalendar.reach;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('datesMonthBefore'),
              tooltip: 'Month before',
              icon: const Icon(Icons.chevron_left),
              onPressed: _page > 0 ? () => _go(_page - 1) : null,
            ),
            Expanded(
              child: Text(
                formatMonth(_monthOf(_page)),
                key: const Key('datesMonth'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const Key('datesMonthAfter'),
              tooltip: 'Month after',
              icon: const Icon(Icons.chevron_right),
              onPressed: _page < last ? () => _go(_page + 1) : null,
            ),
          ],
        ),
        SizedBox(
          height: DatesCalendar.height,
          child: PageView.builder(
            key: const Key('datesCalendar'),
            controller: _pages,
            itemCount: last + 1,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, page) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _Month(
                month: _monthOf(page),
                book: widget.book,
                today: widget.today,
                picked: widget.picked,
                onDay: widget.onDay,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Month extends StatelessWidget {
  final DateTime month;
  final DateBook book;
  final DateTime today;
  final DateTime? picked;
  final ValueChanged<DateTime> onDay;

  const _Month({
    required this.month,
    required this.book,
    required this.today,
    required this.picked,
    required this.onDay,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final first = DateTime(month.year, month.month);
    final start = addDays(first, -(first.weekday - 1));
    final last = DateTime(month.year, month.month + 1, 0);
    final weeks = (daysBetween(start, last) ~/ 7) + 1;
    return Column(
      children: [
        SizedBox(
          height: 24,
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    weekdayShort(addDays(start, i)).substring(0, 1),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textMuted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        for (var w = 0; w < weeks; w++)
          SizedBox(
            height: DatesCalendar.row,
            child: Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: addDays(start, w * 7 + d).month == month.month
                        ? _Day(
                            day: addDays(start, w * 7 + d),
                            dates: book.on(addDays(start, w * 7 + d)),
                            today: today,
                            picked: picked,
                            onDay: onDay,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Day extends StatelessWidget {
  final DateTime day;
  final List<DateEntry> dates;
  final DateTime today;
  final DateTime? picked;
  final ValueChanged<DateTime> onDay;

  const _Day({
    required this.day,
    required this.dates,
    required this.today,
    required this.picked,
    required this.onDay,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isToday = day == today;
    final isPicked = day == picked;
    // Each of its dates' colours once.
    final kinds = [
      for (final d in dates)
        if (!dates.takeWhile((o) => o != d).any((o) => o.type == d.type))
          d.type.colour,
    ];
    final key = '${day.year}-${day.month}-${day.day}';
    return Semantics(
      button: true,
      selected: isPicked,
      label: '${formatDayLong(day)}'
          '${dates.isEmpty ? '' : ', ${dates.map((d) => d.title).join(', ')}'}',
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('datesDay-$key'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onDay(day),
        child: Padding(
          padding: const EdgeInsets.all(DatesCalendar.gap / 2),
          child: CustomPaint(
            key: Key('datesMark-$key'),
            painter: DateMarkPainter(
              colours: kinds,
              count: dates.length,
              empty: colors.card,
              ink: DateColours.ink,
              today: isToday ? colors.textPrimary : null,
              picked: isPicked ? colors.accent : null,
            ),
            child: Center(
              child: Text(
                '${day.day}',
                style: TextStyle(
                  color:
                      kinds.isNotEmpty ? DateColours.ink : colors.textPrimary,
                  fontWeight: isToday || dates.isNotEmpty
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A day's square on the Dates calendar: in its dates' [colours], side by
/// side ([empty] with none), a dot in [ink] for each of its dates if it
/// has more than one ([count]), outlined in [today] if it's today, and
/// smaller within a ring in [picked] if it's the picked day.
class DateMarkPainter extends CustomPainter {
  final List<Color> colours;
  final int count;
  final Color empty;
  final Color ink;
  final Color? today;
  final Color? picked;

  const DateMarkPainter({
    required this.colours,
    required this.count,
    required this.empty,
    required this.ink,
    this.today,
    this.picked,
  });

  static const _corner = 8.0;

  /// No more dots than fit; the day's own list has them all.
  static const _mostDots = 4;

  int get dots => count < 2 ? 0 : count.clamp(2, _mostDots);

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    RRect outline(double inset) => RRect.fromRectAndRadius(
        whole.deflate(inset), Radius.circular(_corner - inset / 2));
    Paint line(Color colour) => Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final inset = picked == null ? 0.0 : 4.0;
    final square = outline(inset);
    canvas.save();
    canvas.clipRRect(square);
    final fills = colours.isEmpty ? [empty] : colours;
    final width = square.width / fills.length;
    for (final (i, colour) in fills.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(
            square.left + i * width, square.top, width, square.height),
        // Side by side with no seam between.
        Paint()
          ..color = colour
          ..isAntiAlias = false,
      );
    }
    canvas.restore();

    const apart = 6.0;
    for (var i = 0; i < dots; i++) {
      canvas.drawCircle(
        Offset(
            whole.center.dx + (i - (dots - 1) / 2) * apart, square.bottom - 5),
        1.75,
        Paint()..color = ink,
      );
    }
    if (today case final colour?) {
      canvas.drawRRect(outline(inset + 1), line(colour));
    }
    if (picked case final colour?) {
      canvas.drawRRect(outline(1), line(colour));
    }
  }

  @override
  bool shouldRepaint(DateMarkPainter old) =>
      !listEquals(old.colours, colours) ||
      old.count != count ||
      old.empty != empty ||
      old.ink != ink ||
      old.today != today ||
      old.picked != picked;
}
