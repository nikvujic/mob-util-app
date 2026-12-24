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
import 'package:the_app/pages/hub/page_gate.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/widgets/bottom_actions.dart';
import 'package:the_app/widgets/empty_state.dart';
import 'package:the_app/widgets/pull_down_list.dart';

extension PressureBandLook on PressureBand {
  Color get colour => switch (this) {
        PressureBand.low => HeartColours.low,
        PressureBand.normal => HeartColours.good,
        PressureBand.elevated => HeartColours.elevated,
        PressureBand.stage1 => HeartColours.raised,
        PressureBand.stage2 => HeartColours.high,
      };
}

extension PulseBandLook on PulseBand {
  Color get colour => switch (this) {
        PulseBand.low => HeartColours.low,
        PulseBand.normal => HeartColours.good,
        PulseBand.raised => HeartColours.raised,
        PulseBand.high => HeartColours.high,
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
String readingAgo(DateTime at, DateTime now) {
  final minutes = now.difference(at).inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min ago';
  final time = readingTime(at);
  return switch (daysBetween(at, now)) {
    0 => 'Today, $time',
    1 => 'Yesterday, $time',
    _ => '${formatDay(at, today: now)}, $time',
  };
}

/// Blood pressure and pulse (`docs/HEART_SPEC.md`): a banner with the
/// latest of each and the last 7 days, then every day's measurements,
/// newest first, built as they scroll into view. A tap on a measurement
/// opens it; + makes one; History lists them all.
class HeartPage extends ConsumerStatefulWidget {
  const HeartPage({super.key});

  @override
  ConsumerState<HeartPage> createState() => _HeartPageState();
}

class _HeartPageState extends ConsumerState<HeartPage> {
  /// Keeps "5 min ago" (and *Today*) true while the page stays open.
  late final Timer _tick;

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
    return Scaffold(
      appBar: AppBar(title: Text(HubTool.heart.label)),
      body: book.isEmpty
          ? const EmptyState(
              icon: Icons.monitor_heart_outlined,
              message: 'No measurements',
            )
          : PullDownList(
              bottomSpace: BottomActions.contentClearance,
              slivers: [
                SliverToBoxAdapter(child: _Banner(book: book, now: now)),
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

/// The latest blood pressure and pulse, large (each opens its
/// measurement), and the last 7 days.
class _Banner extends StatelessWidget {
  final HeartBook book;
  final DateTime now;

  const _Banner({required this.book, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pressure = book.latestPressure;
    final pulse = book.latestPulse;
    final week = book.lastDays(7, now);
    final averages = [
      if (week.upper != null) '${week.upper}/${week.lower} mmHg',
      if (week.pulse != null) '${week.pulse} bpm',
    ];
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
                  child: _Latest(
                    key: const Key('latestPressure'),
                    title: 'Blood pressure',
                    value: pressure == null
                        ? null
                        : '${pressure.upper}/${pressure.lower}',
                    unit: 'mmHg',
                    band: pressure?.pressureBand?.label,
                    colour: pressure?.pressureBand?.colour,
                    reading: pressure,
                    now: now,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: _Latest(
                    key: const Key('latestPulse'),
                    title: 'Pulse',
                    value: pulse == null ? null : '${pulse.pulse}',
                    unit: 'bpm',
                    band: pulse?.pulseBand?.label,
                    colour: pulse?.pulseBand?.colour,
                    reading: pulse,
                    now: now,
                  ),
                ),
              ],
            ),
            Divider(height: 1, color: colors.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Text(
                key: const Key('heartWeek'),
                week.count == 0
                    ? 'Nothing measured in the last 7 days'
                    : 'Last 7 days: average ${averages.join(' · ')}'
                        '${week.palpitations == 0 ? '' : '\nPalpitations '
                            'felt ${countOf(week.palpitations, 'time', 'times')}'}',
                style: TextStyle(color: colors.textSecondary, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Latest extends StatelessWidget {
  final String title;
  final String? value;
  final String unit;
  final String? band;
  final Color? colour;
  final HeartReading? reading;
  final DateTime now;

  const _Latest({
    super.key,
    required this.title,
    required this.value,
    required this.unit,
    required this.band,
    required this.colour,
    required this.reading,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final r = reading;
    return InkWell(
      onTap: r == null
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
                      TextSpan(
                        text: ' $unit',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                band!,
                style: TextStyle(color: colour, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                readingAgo(r.at, now),
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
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

  const ReadingRow({
    super.key,
    required this.reading,
    required this.leading,
    this.leadingWidth = 52,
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
    return InkWell(
      onTap: () => openHeartPage(context, HeartReadingPage(readingId: r.id)),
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
                r.pressureBand?.colour,
                Icons.speed,
              ),
            ),
            Expanded(
              flex: 3,
              child: _value(
                context,
                r.pulse == null ? null : '${r.pulse}',
                r.pulseBand?.label,
                r.pulseBand?.colour,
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
          ],
        ),
      ),
    );
  }
}
