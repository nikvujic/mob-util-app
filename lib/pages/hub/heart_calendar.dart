import 'package:flutter/material.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/heart_stats.dart';
import 'package:the_app/pages/hub/heart.dart';

/// The measurements as a month calendar, as Medicine's: weeks as rows,
/// Monday first, each day in the colour of its worst measurement of
/// [kind], a dot for palpitations. It opens on this month; older ones are
/// to the left. A tap on a day with measurements picks it.
class HeartCalendar extends StatefulWidget {
  final HeartBook book;
  final HeartKind kind;
  final DateTime today;
  final DateTime? picked;
  final ValueChanged<DateTime> onDay;

  const HeartCalendar({
    super.key,
    required this.book,
    required this.kind,
    required this.today,
    required this.picked,
    required this.onDay,
  });

  static const _cell = 42.0;
  static const _gap = 4.0;

  @override
  State<HeartCalendar> createState() => _HeartCalendarState();
}

class _HeartCalendarState extends State<HeartCalendar> {
  final _pages = PageController();

  /// Page 0 is this month; each page after it a month earlier.
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) => _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final days = {for (final (day, own) in widget.book.days) day: own};
    // One rounded a little ahead may be in the next month already.
    final latest = widget.book.readings.firstOrNull?.at ?? widget.today;
    final oldest = widget.book.readings.lastOrNull?.at ?? widget.today;
    final newest = latest.isAfter(widget.today) ? latest : widget.today;
    final months =
        (newest.year - oldest.year) * 12 + newest.month - oldest.month + 1;
    final page = _page.clamp(0, months - 1);
    DateTime monthOf(int page) => DateTime(newest.year, newest.month - page);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('heartOlder'),
              tooltip: 'Month before',
              icon: const Icon(Icons.chevron_left),
              onPressed: page + 1 < months ? () => _go(page + 1) : null,
            ),
            Expanded(
              child: Text(
                formatMonth(monthOf(page)),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const Key('heartNewer'),
              tooltip: 'Month after',
              icon: const Icon(Icons.chevron_right),
              onPressed: page > 0 ? () => _go(page - 1) : null,
            ),
          ],
        ),
        SizedBox(
          // Six weeks fit any month.
          height: 24 + 6 * (HeartCalendar._cell + HeartCalendar._gap),
          child: PageView.builder(
            key: const Key('heartCalendar'),
            controller: _pages,
            reverse: true,
            itemCount: months,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, page) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _month(context, monthOf(page), days),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (final band in widget.kind.bands)
                HeartLegend(label: band.label, colour: band.level.colour),
              const HeartLegend(label: 'Palpitations', colour: null),
            ],
          ),
        ),
      ],
    );
  }

  Widget _month(BuildContext context, DateTime month,
      Map<DateTime, List<HeartReading>> days) {
    final start = addDays(month, -(month.weekday - 1));
    final last = DateTime(month.year, month.month + 1, 0);
    final weeks = daysBetween(start, last) ~/ 7 + 1;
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
                    style: TextStyle(
                        color: context.colors.textMuted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
        for (var w = 0; w < weeks; w++)
          Padding(
            padding: const EdgeInsets.only(bottom: HeartCalendar._gap),
            child: Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: HeartCalendar._gap / 2),
                      child: _day(context, addDays(start, w * 7 + d), month,
                          days[addDays(start, w * 7 + d)] ?? const []),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _day(BuildContext context, DateTime day, DateTime month,
      List<HeartReading> readings) {
    final colors = context.colors;
    if (day.month != month.month) {
      return const SizedBox(height: HeartCalendar._cell);
    }
    final level = widget.kind.worstOf(readings);
    final palpitations = readings.any((r) => r.palpitations);
    final isPicked = day == widget.picked;
    final isToday = daysBetween(day, widget.today) == 0;
    // Dark on the bright fills.
    final ink = level != null
        ? colors.background
        : readings.isNotEmpty
            ? colors.textPrimary
            : colors.textMuted;
    final square = Container(
      key: Key('heartDay-${day.year}-${day.month}-${day.day}'),
      height: HeartCalendar._cell,
      decoration: BoxDecoration(
        color: level?.colour,
        borderRadius: BorderRadius.circular(8),
        border:
            isToday ? Border.all(color: colors.textPrimary, width: 2) : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            '${day.day}',
            style: TextStyle(
              color: ink,
              fontWeight: readings.isEmpty ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
          if (palpitations)
            Positioned(bottom: 4, child: HeartDot(colour: ink, size: 5)),
        ],
      ),
    );
    if (readings.isEmpty) return ExcludeSemantics(child: square);
    // The one picked: a ring round it, apart from its colour.
    final shown = isPicked
        ? Container(
            height: HeartCalendar._cell,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              border: Border.all(color: colors.accent, width: 2),
              borderRadius: BorderRadius.circular(11),
            ),
            child: square,
          )
        : square;
    return Semantics(
      button: true,
      selected: isPicked,
      label: '${formatDayLong(day)}: '
          '${widget.kind.label.toLowerCase()} '
          '${level?.label.toLowerCase() ?? 'not measured'}'
          '${palpitations ? ', palpitations' : ''}',
      excludeSemantics: true,
      onTap: () => widget.onDay(day),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onDay(day),
        child: shown,
      ),
    );
  }
}

/// What a colour means (null: the dot of palpitations).
class HeartLegend extends StatelessWidget {
  final String label;
  final Color? colour;

  const HeartLegend({super.key, required this.label, required this.colour});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (colour == null)
            const HeartDot()
          else
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style:
                  TextStyle(color: context.colors.textSecondary, fontSize: 12),
            ),
          ),
        ],
      );
}
