import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/pages/hub/heart_reading_page.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/widgets/back_to_top.dart';
import 'package:the_app/widgets/confirm_dialog.dart';
import 'package:the_app/widgets/pull_down_list.dart';
import 'package:the_app/widgets/selection.dart';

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
/// under its month, filtered by the chips on top. A tap opens one; holding
/// one starts picking several, to delete them together.
class HeartHistoryPage extends ConsumerStatefulWidget {
  const HeartHistoryPage({super.key});

  @override
  ConsumerState<HeartHistoryPage> createState() => _HeartHistoryPageState();
}

class _HeartHistoryPageState extends ConsumerState<HeartHistoryPage> {
  HeartFilter _filter = HeartFilter.all;
  final _selection = SelectionController();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  List<HeartReading> _shownOf(HeartBook book) => [
        for (final r in book.readings)
          if (_filter.shows(r)) r,
      ];

  /// Only what's in sight stays picked: nothing hidden is ever deleted.
  void _dropHidden(HeartBook book) =>
      _selection.retain(_shownOf(book).map((r) => r.id));

  Future<void> _deleteSelected() async {
    final count = _selection.count;
    final what = countOf(count, 'measurement', 'measurements');
    final confirmed = await showConfirmDialog(
      context,
      title: count == 1 ? 'Delete this measurement?' : 'Delete $what?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final notifier = ref.read(heartProvider.notifier);
    final deleted = [
      for (final r in ref.read(heartProvider).readings)
        if (_selection.isSelected(r.id)) r,
    ];
    notifier.deleteAll({for (final r in deleted) r.id});
    _selection.clear();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(count == 1 ? 'Measurement deleted' : '$what deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => notifier.restore(deleted),
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(heartProvider, (_, book) => _dropHidden(book));
    return SelectionPopScope(
      controller: _selection,
      child: ListenableBuilder(
        listenable: _selection,
        builder: (context, _) =>
            _page(context, _shownOf(ref.watch(heartProvider))),
      ),
    );
  }

  Widget _page(BuildContext context, List<HeartReading> shown) {
    final colors = context.colors;
    final selecting = _selection.isActive;
    // Month headings and rows in one list, built as they come into view.
    final items = <Object>[];
    DateTime? month;
    for (final r in shown) {
      final own = DateTime(r.at.year, r.at.month);
      if (own != month) items.add(month = own);
      items.add(r);
    }
    return Scaffold(
      appBar: selecting
          ? SelectionAppBar(count: _selection.count)
          : AppBar(title: const Text('History')),
      floatingActionButton: selecting
          ? SelectionActions(
              allSelected: _selection.count == shown.length,
              onSelectAll: () => _selection.selectAll(shown.map((r) => r.id)),
              onDeselectAll: _selection.clear,
              onDelete: _deleteSelected,
            )
          : null,
      body: BackToTop(
        enabled: !selecting,
        child: PullDownList(
          bottomSpace: SelectionActions.listBottomSpace,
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
                        onSelected: (_) {
                          setState(() => _filter = filter);
                          _dropHidden(ref.read(heartProvider));
                        },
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
                    selected: selecting ? _selection.isSelected(r.id) : null,
                    onTap: () => _selection.handleTap(
                      r.id,
                      () => openHeartPage(
                          context, HeartReadingPage(readingId: r.id)),
                    ),
                    onLongPress: () => _selection.handleLongPress(r.id),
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
