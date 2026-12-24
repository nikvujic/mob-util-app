import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/hub_tool.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/providers/section_data_provider.dart';

import '../helpers.dart';

/// The Heart page (spec `docs/HEART_SPEC.md`): its banner and days, the
/// form's saving rules, a measurement's page, History, Clear data.
void main() {
  late ProviderContainer container;
  late DateTime now;

  Future<void> start(WidgetTester tester,
      {List<HeartReading> readings = const []}) async {
    now = DateTime(2026, 12, 24, 13, 20, 40);
    container = await pumpApp(tester, clock: () => now);
    container.read(heartProvider.notifier).replaceAll(HeartBook(readings));
    await openTab(tester, 'Hub');
    await tester.ensureVisible(find.byTooltip('Heart'));
    await tester.tap(find.byTooltip('Heart'));
    await tester.pumpAndSettle();
  }

  List<HeartReading> saved() => container.read(heartProvider).readings;

  Future<void> add(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Add a measurement'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.byKey(Key(field)), text);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  bool focused(WidgetTester tester, String field) =>
      tester.widget<TextField>(find.byKey(Key(field))).focusNode!.hasFocus;

  final morning = HeartReading(
      id: 'm', at: DateTime(2026, 12, 24, 8, 5), upper: 118, lower: 76);
  final evening = HeartReading(
      id: 'e',
      at: DateTime(2026, 12, 23, 21, 30),
      upper: 142,
      lower: 88,
      pulse: 104,
      palpitations: true,
      note: 'Coffee');

  testWidgets('empty; a new one is saved as typed, the time now',
      (tester) async {
    await start(tester);
    expect(find.text('No measurements'), findsOneWidget);
    await add(tester);
    expect(focused(tester, 'heartUpper'), isTrue);
    await type(tester, 'heartUpper', '128');
    expect(focused(tester, 'heartLower'), isTrue, reason: 'on by itself');
    expect(saved(), isEmpty, reason: 'half a blood pressure');
    await type(tester, 'heartLower', '7');
    expect(focused(tester, 'heartLower'), isTrue);
    await type(tester, 'heartLower', '78');
    expect(focused(tester, 'heartPulse'), isTrue);
    await type(tester, 'heartPulse', '72');
    final r = saved().single;
    expect((r.upper, r.lower, r.pulse), (128, 78, 72));
    expect(r.at, DateTime(2026, 12, 24, 13, 20), reason: 'to the minute');
    expect(find.textContaining('Elevated', findRichText: true), findsOneWidget);

    await pressBack(tester);
    expect(find.text('Save new measurement?'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('reading-${r.id}')), findsOneWidget);
    expect(find.text('Just now'), findsNWidgets(2));
  });

  testWidgets('pulse alone is enough; Discard drops a new one', (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartPulse', '48');
    expect(saved().single.hasPressure, isFalse);
    await pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(saved(), isEmpty);
    // Nothing entered: just leaves.
    await add(tester);
    await pressBack(tester);
    expect(appBarTitle('Heart'), findsOneWidget);
  });

  testWidgets('half a blood pressure, or only a note: back says so',
      (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartUpper', '128');
    expect(find.text('Missing'), findsNothing, reason: 'still in the lower');
    await type(tester, 'heartPulse', '72');
    expect(find.text('Missing'), findsOneWidget);
    await pressBack(tester);
    expect(find.textContaining('The lower number is missing.'), findsOneWidget);
    expect(find.textContaining('72 bpm'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    await type(tester, 'heartLower', '130');
    expect(find.text('Must be under the upper'), findsOneWidget);
    expect(saved().single.hasPressure, isFalse);
    await pressBack(tester);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(saved().single.pulse, 72);

    await add(tester);
    await type(tester, 'heartNote', 'Dizzy');
    await pressBack(tester);
    expect(find.textContaining('It needs a blood pressure or a pulse.'),
        findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(saved(), hasLength(1));
  });

  testWidgets('a number out of range is said, and what was saved stays',
      (tester) async {
    await start(tester, readings: [evening]);
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    expect(appBarTitle('Measurement'), findsOneWidget);
    await type(tester, 'heartUpper', '1');
    expect(saved().single, evening, reason: 'being typed again');
    await type(tester, 'heartUpper', '999');
    expect(find.text('50 to 300'), findsOneWidget);
    expect(saved().single, evening);
    await type(tester, 'heartUpper', '');
    await type(tester, 'heartLower', '');
    await type(tester, 'heartPulse', '');
    expect((saved().single.upper, saved().single.pulse), (null, 104),
        reason: 'the last number out would leave nothing');
    await type(tester, 'heartUpper', '150');
    await type(tester, 'heartLower', '90');
    expect(saved().single.upper, 150);
    await pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(saved().single, evening, reason: 'as it was');
  });

  testWidgets('Round: to the nearest half hour and back; a time ahead is now',
      (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartPulse', '70');
    await tapKey(tester, 'heartRound');
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 30));
    expect(find.text('13:30'), findsOneWidget);
    await tapKey(tester, 'heartRound');
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 20));
    await tapKey(tester, 'heartRound');

    // The time picker, by its keyboard: 18:00 hasn't come yet.
    await tapKey(tester, 'heartTime');
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
        of: find.byType(TimePickerDialog), matching: find.byType(TextField));
    await tester.enterText(fields.first, '18');
    await tester.enterText(fields.last, '00');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 20));
    expect(find.textContaining('hasn\'t come yet'), findsOneWidget);

    await tapKey(tester, 'heartDay');
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(saved().single.at, DateTime(2026, 12, 20, 13, 20));
  });

  testWidgets('very high says what to do', (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartUpper', '180');
    await type(tester, 'heartLower', '90');
    expect(find.byKey(const Key('veryHigh')), findsNothing);
    await type(tester, 'heartUpper', '181');
    expect(find.byKey(const Key('veryHigh')), findsOneWidget);
  });

  testWidgets('the banner: the latest of each, and the last 7 days',
      (tester) async {
    await start(tester, readings: [morning, evening]);
    final banner = find.byKey(const Key('heartBanner'));
    Finder inBanner(String text) => find.descendant(
        of: banner, matching: find.textContaining(text, findRichText: true));
    expect(inBanner('118/76'), findsOneWidget);
    expect(inBanner('104'), findsWidgets);
    expect(inBanner('Today, 08:05'), findsOneWidget);
    expect(inBanner('Yesterday, 21:30'), findsOneWidget);
    expect(inBanner('average 130/82 mmHg · 104 bpm'), findsOneWidget);
    expect(inBanner('felt 1 time'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    // Each of its halves opens its own measurement.
    await tester.tap(find.byKey(const Key('latestPulse')));
    await tester.pumpAndSettle();
    expect(find.text('Coffee'), findsOneWidget);
  });

  testWidgets('"5 min ago" moves on while the page is open', (tester) async {
    await start(tester, readings: [
      HeartReading(id: 'p', at: DateTime(2026, 12, 24, 13, 15), pulse: 60),
    ]);
    expect(find.text('5 min ago'), findsOneWidget);
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 31));
    expect(find.text('7 min ago'), findsOneWidget);
  });

  testWidgets('delete asks, and Undo brings it back', (tester) async {
    await start(tester, readings: [morning, evening]);
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'deleteReading');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(saved(), [morning]);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(saved(), [morning, evening]);
  });

  testWidgets('years of measurements: only the days in view are built',
      (tester) async {
    await start(tester, readings: [
      for (var i = 0; i < 1000; i++)
        HeartReading(id: 'r$i', at: DateTime(2026, 12, 24 - i, 8), pulse: 60),
    ]);
    expect(find.byType(ReadingRow).evaluate().length, lessThan(30));
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.byType(ReadingRow).evaluate().length, lessThan(30));
  });

  testWidgets('History: under months, filtered, a tap opens one',
      (tester) async {
    await start(tester, readings: [
      morning,
      evening,
      HeartReading(id: 'n', at: DateTime(2026, 11, 2, 7), pulse: 58),
    ]);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(find.text('NOVEMBER 2026'), findsOneWidget);
    Set<String> rows() => {
          for (final id in ['m', 'e', 'n'])
            if (find.byKey(Key('history-$id')).evaluate().isNotEmpty) id,
        };
    expect(rows(), {'m', 'e', 'n'});
    for (final (filter, ids) in [
      ('pressure', {'m', 'e'}),
      ('pulse', {'e', 'n'}),
      ('palpitations', {'e'}),
      ('note', {'e'}),
    ]) {
      await tapKey(tester, 'heartFilter-$filter');
      expect(rows(), ids, reason: filter);
    }
    await tester.tap(find.byKey(const Key('history-e')));
    await tester.pumpAndSettle();
    expect(appBarTitle('Measurement'), findsOneWidget);
  });

  testWidgets('accessible: tap targets, labels, contrast', (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    await start(tester, readings: [
      morning,
      evening,
      HeartReading(
          id: 'l',
          at: DateTime(2026, 12, 22, 9),
          upper: 85,
          lower: 50,
          pulse: 130),
    ]);
    await check();
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    await check();
    semantics.dispose();
  });

  testWidgets('large text fits; Clear data empties it', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, readings: [morning, evening]);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await pressBack(tester);
    await add(tester);
    expect(tester.takeException(), isNull);
    final data = container.read(sectionDataProvider);
    expect(data.countOf(HubTool.heart), 2);
    data.clearOf(HubTool.heart);
    expect(saved(), isEmpty);
  });
}
