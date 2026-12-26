import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/core/clock.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/hub_tool.dart';
import 'package:the_app/pages/hub/heart_history.dart';
import 'package:the_app/pages/hub/heart_reading_page.dart';
import 'package:the_app/pages/hub/heart_stats_card.dart';
import 'package:the_app/pages/hub/page_gate.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/widgets/bottom_actions.dart';
import 'package:the_app/widgets/empty_state.dart';
import 'package:the_app/widgets/pull_down_list.dart';

extension HeartLevelLook on HeartLevel {
  Color get colour => switch (this) {
        HeartLevel.normal => HeartColours.good,
        HeartLevel.low => HeartColours.low,
        HeartLevel.elevated => HeartColours.elevated,
        HeartLevel.raised => HeartColours.raised,
        HeartLevel.high => HeartColours.high,
      };
}

/// Opens one of the Heart page's own pages, behind its lock.
void openHeartPage(BuildContext context, Widget page) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PageGate(page: HubTool.heart, child: page),
    ),
  );
}

/// `08:05`.
String readingTime(DateTime at) => formatMinutes(at.hour * 60 + at.minute);

/// How long ago [at] was: "Just now" (or rounded a little ahead),
/// "5 min ago", "Today, 08:10", "Yesterday, 21:30", then the day.
/// [inLine]: within a line ("just now", "today, 08:10").
String readingAgo(DateTime at, DateTime now, {bool inLine = false}) {
  String word(String w) => inLine ? w.toLowerCase() : w;
  final minutes = now.difference(at).inMinutes;
  if (minutes < 1) return word('Just now');
  if (minutes < 60) return '$minutes min ago';
  final time = readingTime(at);
  return switch (daysBetween(at, now)) {
    0 => '${word('Today')}, $time',
    1 => '${word('Yesterday')}, $time',
    _ => '${formatDay(at, today: now)}, $time',
  };
}

/// Blood pressure and pulse (`docs/HEART_SPEC.md`): a banner with the
/// last 7 days' averages, their days and the last measurement, opening in
/// place into the full stats ([HeartStatsCard]; back closes them); then
/// every day's measurements, newest first, built as they scroll into view.
/// A tap on a measurement opens it; + makes one; History lists them all.
class HeartPage extends ConsumerStatefulWidget {
  const HeartPage({super.key});

  @override
  ConsumerState<HeartPage> createState() => _HeartPageState();
}

class _HeartPageState extends ConsumerState<HeartPage> {
  /// Keeps "5 min ago" (and *Today*) true while the page stays open.
  late final Timer _tick;

  /// The banner is open into the full stats.
  bool _stats = false;
  final _top = GlobalKey();

  void _closeStats() {
    setState(() => _stats = false);
    // The list just got shorter above: back to its top, not lost in it.
    if (_top.currentContext case final top?) PullDownList.scrollToTop(top);
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = ref.watch(heartProvider);
    final now = ref.watch(clockProvider)();
    final days = book.days;
    final stats = _stats && !book.isEmpty;
    return PopScope(
      canPop: !stats,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeStats();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(HubTool.heart.label)),
        body: book.isEmpty
            ? const EmptyState(
                icon: Icons.monitor_heart_outlined,
                message: 'No measurements',
              )
            : PullDownList(
                bottomSpace: BottomActions.contentClearance,
                slivers: [
                  SliverToBoxAdapter(
                    key: _top,
                    child: stats
                        ? HeartStatsCard(
                            book: book,
                            now: now,
                            onClose: _closeStats,
                          )
                        : _Banner(
                            book: book,
                            now: now,
                            onStats: () => setState(() => _stats = true),
                          ),
                  ),
                  SliverList.builder(
                    itemCount: days.length,
                    itemBuilder: (context, index) {
                      final (day, readings) = days[index];
                      return _Day(
                        key: ValueKey(day),
                        day: day,
                        readings: readings,
                        now: now,
                      );
                    },
                  ),
                ],
              ),
        floatingActionButton: BottomActions(
          side: HandSide.right,
          actions: [
            BottomAction(
              icon: Icons.history,
              tooltip: 'History',
              enabled: !book.isEmpty,
              onPressed: () => openHeartPage(context, const HeartHistoryPage()),
            ),
            BottomAction(
              icon: Icons.add,
              tooltip: 'Add a measurement',
              primary: true,
              onPressed: () => openHeartPage(context, const HeartReadingPage()),
            ),
          ],
        ),
      ),
    );
  }
}

/// A heading over a group (a day, a month), in the accent colour.
class HeartHeading extends StatelessWidget {
  final String text;

  const HeartHeading(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            color: context.colors.accent,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1,
          ),
        ),
      );
}

/// The last 7 days: the average blood pressure and pulse, large, each
/// against the 7 days before; a circle per day in its worst measurement's
/// colour; and the last measurement (a tap opens it). One of the two not
/// measured in these days shows its latest instead.
class _Banner extends StatelessWidget {
  static const _days = 7;

  final HeartBook book;
  final DateTime now;

  final VoidCallback onStats;

  const _Banner({
    required this.book,
    required this.now,
    required this.onStats,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final week = book.lastDays(_days, now);
    final before = book.daysBefore(_days, now);
    final pressure = book.latestPressure;
    final pulse = book.latestPulse;
    final last = book.readings.first;
    final upper = week.upper ?? pressure?.upper;
    final lower = week.lower ?? pressure?.lower;
    final beats = week.pulse ?? pulse?.pulse;
    final pressureBand = upper == null ? null : PressureBand.of(upper, lower!);
    final pulseBand = beats == null ? null : PulseBand.of(beats);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        key: const Key('heartBanner'),
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: _Figure(
                    key: const Key('bannerPressure'),
                    title: 'Blood pressure',
                    value: upper == null ? null : '$upper/$lower',
                    unit: 'mmHg',
                    band: pressureBand?.label,
                    colour: pressureBand?.level.colour,
                    average: week.upper,
                    before: before.upper,
                    latest: pressure,
                    now: now,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: _Figure(
                    key: const Key('bannerPulse'),
                    title: 'Pulse',
                    value: beats == null ? null : '$beats',
                    unit: 'bpm',
                    band: pulseBand?.label,
                    colour: pulseBand?.level.colour,
                    average: week.pulse,
                    before: before.pulse,
                    latest: pulse,
                    now: now,
                  ),
                ),
              ],
            ),
            if (week.count == 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Text(
                  'Nothing measured in the last $_days days',
                  style: TextStyle(color: colors.textSecondary),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                child: Row(
                  children: [
                    for (var i = _days - 1; i >= 0; i--)
                      Expanded(
                        child: _DayMark(
                          day: addDays(dayOf(now), -i),
                          readings: book.on(addDays(dayOf(now), -i)),
                        ),
                      ),
                  ],
                ),
              ),
              if (week.palpitations > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      const HeartDot(),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Palpitations felt '
                          '${countOf(week.palpitations, 'time', 'times')}',
                          style: TextStyle(
                              color: colors.textSecondary, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            Divider(height: 1, color: colors.divider),
            Row(
              children: [
                Expanded(
                  child: week.count == 0
                      ? const SizedBox()
                      : InkWell(
                          key: const Key('heartLast'),
                          onTap: () => openHeartPage(
                              context, HeartReadingPage(readingId: last.id)),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                            child: _lastLine(context, last),
                          ),
                        ),
                ),
                TextButton.icon(
                  key: const Key('openStats'),
                  onPressed: onStats,
                  icon: const Icon(Icons.bar_chart, size: 18),
                  label: const Text('Stats'),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _lastLine(BuildContext context, HeartReading r) {
    TextSpan number(String text, HeartLevel level) => TextSpan(
          text: text,
          style: TextStyle(color: level.colour, fontWeight: FontWeight.w600),
        );
    return Text.rich(
      TextSpan(
        style: TextStyle(color: context.colors.textSecondary),
        children: [
          const TextSpan(text: 'Last: '),
          if (r.pressureBand case final band?)
            number('${r.upper}/${r.lower}', band.level),
          if (r.hasPressure && r.pulse != null) const TextSpan(text: ' · '),
          if (r.pulseBand case final band?)
            number('${r.pulse} bpm', band.level),
          TextSpan(text: ', ${readingAgo(r.at, now, inLine: true)}'),
        ],
      ),
    );
  }
}

/// The mark of palpitations on a day.
class HeartDot extends StatelessWidget {
  /// The text's, if null.
  final Color? colour;
  final double size;

  const HeartDot({super.key, this.colour, this.size = 6});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colour ?? context.colors.textPrimary,
          shape: BoxShape.circle,
        ),
      );
}

/// One of the last days: its weekday's letter, and its number in a circle
/// of its worst measurement's colour (none: empty), a dot under it for
/// palpitations.
class _DayMark extends StatelessWidget {
  final DateTime day;
  final List<HeartReading> readings;

  const _DayMark({required this.day, required this.readings});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final level = readings.isEmpty
        ? null
        : readings
            .map((r) => r.level)
            .reduce((a, b) => a.index >= b.index ? a : b);
    final palpitations = readings.any((r) => r.palpitations);
    return Semantics(
      label: '${formatDayLong(day)}: ${level?.label ?? 'not measured'}'
          '${palpitations ? ', palpitations' : ''}',
      excludeSemantics: true,
      child: Column(
        key: Key('dayMark-${day.day}'),
        children: [
          Text(
            weekdayShort(day).substring(0, 1),
            style: TextStyle(color: colors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: level?.colour,
              shape: BoxShape.circle,
              border: level == null
                  ? Border.all(color: colors.divider, width: 1.5)
                  : null,
            ),
            child: FittedBox(
              child: Text(
                '${day.day}',
                style: TextStyle(
                  color: level == null ? colors.textMuted : colors.background,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(height: 6, child: palpitations ? const HeartDot() : null),
        ],
      ),
    );
  }
}

/// A large number of the banner: the 7 days' [average] with how it moved
/// from [before], or, nothing measured in them, the [latest] (a tap opens
/// it).
class _Figure extends StatelessWidget {
  final String title;
  final String? value;
  final String unit;
  final String? band;
  final Color? colour;
  final int? average;
  final int? before;
  final HeartReading? latest;
  final DateTime now;

  const _Figure({
    super.key,
    required this.title,
    required this.value,
    required this.unit,
    required this.band,
    required this.colour,
    required this.average,
    required this.before,
    required this.latest,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final small = TextStyle(color: colors.textMuted, fontSize: 12);
    final r = latest;
    final a = average, b = before;
    return InkWell(
      onTap: r == null || a != null
          ? null
          : () => openHeartPage(context, HeartReadingPage(readingId: r.id)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 4),
            if (r == null)
              Text('Not measured yet',
                  style: TextStyle(color: colors.textMuted))
            else ...[
              // Always on one line, whatever the text size.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      color: colour,
                      fontSize: 34,
                      fontWeight: FontWeight.w600,
                    ),
                    children: [
                      TextSpan(text: ' $unit', style: small),
                    ],
                  ),
                ),
              ),
              Text(
                band!,
                style: TextStyle(color: colour, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              if (a == null)
                Text(readingAgo(r.at, now), style: small)
              else ...[
                Text('7-day average', style: small),
                if (b != null)
                  Text(
                    a == b
                        ? 'Same as week before'
                        : '${a < b ? '↓' : '↑'} ${(a - b).abs()} '
                            'from week before',
                    semanticsLabel: a == b
                        ? null
                        : '${a < b ? 'Down' : 'Up'} ${(a - b).abs()} '
                            'from the week before',
                    style: small,
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// A day's measurements, a row each.
class _Day extends StatelessWidget {
  final DateTime day;
  final List<HeartReading> readings;
  final DateTime now;

  const _Day({
    super.key,
    required this.day,
    required this.readings,
    required this.now,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HeartHeading(switch (daysBetween(day, now)) {
            0 => 'Today',
            1 => 'Yesterday',
            _ => formatDay(day, today: now),
          }),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Material(
              color: context.colors.card,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, r) in readings.indexed) ...[
                    if (i > 0)
                      Divider(height: 1, color: context.colors.divider),
                    ReadingRow(
                      key: Key('reading-${r.id}'),
                      reading: r,
                      leading: readingTime(r.at),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
}

/// A measurement's row: [leading] (its time), its blood pressure and
/// pulse, each with its band named and coloured, and marks for
/// palpitations and a note. A tap opens it.
class ReadingRow extends StatelessWidget {
  final HeartReading reading;
  final String leading;
  final double leadingWidth;

  /// In place of opening it, where several can be picked (History).
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Picked or not, marked at its end; null outside selection mode.
  final bool? selected;

  const ReadingRow({
    super.key,
    required this.reading,
    required this.leading,
    this.leadingWidth = 52,
    this.onTap,
    this.onLongPress,
    this.selected,
  });

  Widget _value(BuildContext context, String? value, String? band,
      Color? colour, IconData icon) {
    if (value == null) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: colour),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                value,
                style: TextStyle(
                  color: colour,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        Text(
          band!,
          style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final r = reading;
    final row = InkWell(
      onTap: onTap ??
          () => openHeartPage(context, HeartReadingPage(readingId: r.id)),
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(leadingWidth),
              child: Text(
                leading,
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            Expanded(
              flex: 4,
              child: _value(
                context,
                r.hasPressure ? '${r.upper}/${r.lower}' : null,
                r.pressureBand?.label,
                r.pressureBand?.level.colour,
                Icons.speed,
              ),
            ),
            Expanded(
              flex: 3,
              child: _value(
                context,
                r.pulse == null ? null : '${r.pulse}',
                r.pulseBand?.label,
                r.pulseBand?.level.colour,
                Icons.favorite,
              ),
            ),
            // Always as wide, so the numbers line up from row to row.
            SizedBox(
              width: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (r.palpitations)
                    Icon(
                      Icons.monitor_heart_outlined,
                      size: 18,
                      color: colors.accent,
                      semanticLabel: 'Palpitations',
                    ),
                  if (r.note.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(
                        Icons.notes,
                        size: 18,
                        color: colors.textMuted,
                        semanticLabel: 'Has a note',
                      ),
                    ),
                ],
              ),
            ),
            if (selected case final selected?)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected ? colors.accent : colors.textHint,
                ),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return row;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected! ? colors.cardSelected : Colors.transparent,
        child: row,
      ),
    );
  }
}
