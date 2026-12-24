import 'package:flutter/material.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/heart_stats.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/pages/hub/heart_calendar.dart';
import 'package:the_app/pages/hub/heart_graph.dart';

/// The banner opened into the full stats, of blood pressure or pulse: the
/// month calendar (a day tapped lists its measurements), then, over a
/// chosen time, the graph and the numbers.
class HeartStatsCard extends StatefulWidget {
  final HeartBook book;
  final DateTime now;
  final VoidCallback onClose;

  const HeartStatsCard({
    super.key,
    required this.book,
    required this.now,
    required this.onClose,
  });

  @override
  State<HeartStatsCard> createState() => _HeartStatsCardState();
}

class _HeartStatsCardState extends State<HeartStatsCard> {
  late HeartKind _kind =
      widget.book.latestPressure == null ? HeartKind.pulse : HeartKind.pressure;
  HeartRange _range = HeartRange.month;
  DateTime? _day;

  /// When the graph's picked point was, so that it stays picked (or goes)
  /// as measurements change.
  DateTime? _point;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final day = _day;
    final ofDay = day == null ? const <HeartReading>[] : widget.book.on(day);
    final stats =
        HeartStats(widget.book, kind: _kind, range: _range, today: widget.now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        key: const Key('heartStats'),
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: _Chips(
                      values: HeartKind.values,
                      selected: _kind,
                      name: (k) => 'heartKind-${k.name}',
                      label: (k) => k.label,
                      onSelected: (k) => setState(() {
                        _kind = k;
                        _point = null;
                      }),
                    ),
                  ),
                  IconButton(
                    key: const Key('closeStats'),
                    tooltip: 'Close stats',
                    icon: const Icon(Icons.expand_less),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
            HeartCalendar(
              book: widget.book,
              kind: _kind,
              today: widget.now,
              picked: day,
              onDay: (d) => setState(() => _day = d == day ? null : d),
            ),
            if (ofDay.isNotEmpty) ...[
              HeartHeading(formatDay(day!, today: widget.now)),
              for (final r in ofDay)
                ReadingRow(
                  key: Key('dayReading-${r.id}'),
                  reading: r,
                  leading: readingTime(r.at),
                ),
            ],
            const SizedBox(height: 12),
            Divider(height: 1, color: colors.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _Chips(
                values: HeartRange.values,
                selected: _range,
                name: (r) => 'heartRange-${r.name}',
                label: (r) => r.label,
                onSelected: (r) => setState(() {
                  _range = r;
                  _point = null;
                }),
              ),
            ),
            if (stats.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                child: Text(
                  '${_kind.label} not measured in this time',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary),
                ),
              )
            else ...[
              _graph(context, stats),
              _Numbers(stats: stats),
            ],
          ],
        ),
      ),
    );
  }

  Widget _graph(BuildContext context, HeartStats stats) {
    final colors = context.colors;
    final points = stats.points;
    final index = points.indexWhere((p) => p.at == _point);
    final picked = index < 0 ? null : points[index];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Semantics(
              liveRegion: true,
              child: Text(
                picked == null
                    ? switch (stats.step) {
                        HeartStep.each => 'Each measurement',
                        HeartStep.day => "Each day's average",
                        HeartStep.week => "Each week's average",
                        HeartStep.month => "Each month's average",
                      }
                    : _said(picked, stats),
                key: const Key('graphPicked'),
                style: TextStyle(
                  color: picked == null ? colors.textMuted : colors.textPrimary,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          HeartGraph(
            stats: stats,
            points: points,
            picked: picked == null ? null : index,
            onPick: (i) => setState(() => _point = points[i].at),
          ),
          if (stats.kind == HeartKind.pressure)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(
                'Bars go from the lower to the upper number. '
                'Green behind: where each is normal.',
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  String _said(HeartPoint p, HeartStats stats) {
    final date = formatDay(p.at, today: widget.now);
    final when = switch (stats.step) {
      HeartStep.each => '$date, ${readingTime(p.at)}',
      HeartStep.day => date,
      HeartStep.week => 'Week from $date',
      HeartStep.month => formatMonth(p.at),
    };
    final of = p.count > 1 ? ' (average of ${p.count})' : '';
    return '$when: ${p.value.text} ${stats.kind.unit}, '
        '${p.value.band.label}$of';
  }
}

/// A choice of one, as chips.
class _Chips<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) name;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  const _Chips({
    super.key,
    required this.values,
    required this.selected,
    required this.name,
    required this.label,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in values)
            ChoiceChip(
              key: Key(name(v)),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              label: Text(label(v)),
              selected: v == selected,
              onSelected: (_) => onSelected(v),
            ),
        ],
      );
}

/// The chosen time in numbers: average, lowest and highest; the share of
/// each band, as one strip; mornings against evenings.
class _Numbers extends StatelessWidget {
  final HeartStats stats;

  const _Numbers({required this.stats});

  Widget _number(
      BuildContext context, String name, String title, HeartValue? value) {
    final colors = context.colors;
    return Expanded(
      child: Column(
        key: Key(name),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(color: colors.textSecondary, fontSize: 12)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value?.text ?? 'None',
              style: TextStyle(
                color: value?.band.level.colour ?? colors.textMuted,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shares = [
      for (final s in stats.shares)
        if (s.count > 0) s,
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _number(context, 'statAverage', 'Average', stats.average),
              _number(context, 'statLowest', 'Lowest', stats.lowest),
              _number(context, 'statHighest', 'Highest', stats.highest),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _number(context, 'statMorning', 'Morning, before 12:00',
                  stats.morning),
              const SizedBox(width: 12),
              _number(
                  context, 'statEvening', 'Evening, from 18:00', stats.evening),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            countOf(stats.readings.length, 'measurement', 'measurements'),
            style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(
                children: [
                  for (final (i, s) in shares.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: s.count,
                      child: Container(height: 8, color: s.level.colour),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final s in shares)
                HeartLegend(
                    label: '${s.label}: ${s.count}', colour: s.level.colour),
            ],
          ),
        ],
      ),
    );
  }
}
