import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/widgets/back_to_top.dart';
import 'package:the_app/widgets/pull_down_list.dart';

/// Which measurements History shows.
enum HeartFilter {
  all('All'),
  pressure('Blood pressure'),
  pulse('Pulse'),
  palpitations('Palpitations'),
  note('With a note');

  const HeartFilter(this.label);

  final String label;

  bool shows(HeartReading r) => switch (this) {
        all => true,
        pressure => r.hasPressure,
        pulse => r.pulse != null,
        palpitations => r.palpitations,
        note => r.note.trim().isNotEmpty,
      };
}

/// Every measurement (`docs/HEART_SPEC.md`), newest first, a row each
/// under its month, filtered by the chips on top. A tap opens one.
class HeartHistoryPage extends ConsumerStatefulWidget {
  const HeartHistoryPage({super.key});

  @override
  ConsumerState<HeartHistoryPage> createState() => _HeartHistoryPageState();
}

class _HeartHistoryPageState extends ConsumerState<HeartHistoryPage> {
  HeartFilter _filter = HeartFilter.all;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shown = [
      for (final r in ref.watch(heartProvider).readings)
        if (_filter.shows(r)) r,
    ];
    // Month headings and rows in one list, built as they come into view.
    final items = <Object>[];
    DateTime? month;
    for (final r in shown) {
      final own = DateTime(r.at.year, r.at.month);
      if (own != month) items.add(month = own);
      items.add(r);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: BackToTop(
        child: PullDownList(
          bottomSpace: BackToTop.room,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final filter in HeartFilter.values)
                      ChoiceChip(
                        key: Key('heartFilter-${filter.name}'),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(filter.label),
                        selected: _filter == filter,
                        onSelected: (_) => setState(() => _filter = filter),
                      ),
                  ],
                ),
              ),
            ),
            if (shown.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Nothing here',
                    style: TextStyle(color: colors.textMuted),
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, index) => switch (items[index]) {
                final DateTime month => HeartHeading(formatMonth(month)),
                final HeartReading r => ReadingRow(
                    key: Key('history-${r.id}'),
                    reading: r,
                    leadingWidth: 62,
                    leading: '${weekdayShort(r.at)} ${r.at.day}\n'
                        '${readingTime(r.at)}',
                  ),
                _ => const SizedBox(),
              },
            ),
          ],
        ),
      ),
    );
  }
}
